--  SPDX-License-Identifier: Apache-2.0
--  Unit: Compiler.Ledger_Context (body)
--  Abstract: Lowers queries over ledger-supplied spending and minting contexts.

with Ada.Strings.Fixed;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Compiler.Raw_Data;
with Compiler.Script_Info;
with Compiler.Data_Decoding; use Compiler.Data_Decoding;

package body Compiler.Ledger_Context is
   use Compiler.IR;
   function "+" (S : String) return Unbounded_String renames To_Unbounded_String;

   True_Term  : constant String := "(con bool True)";
   False_Term : constant String := "(con bool False)";
   Zero       : constant String := "(con integer 0)";
   One        : constant String := "(con integer 1)";
   Empty_0    : constant String := "(con data (Constr 0 []))";
   Empty_1    : constant String := "(con data (Constr 1 []))";
   Empty_2    : constant String := "(con data (Constr 2 []))";

   ----------------
   -- Query_Name --
   ----------------
   function Query_Name (Kind : Query) return String is
     (case Kind is
         when Signed_By_Op         => "signedBy",
         when Before_Deadline_Op   => "beforeDeadline",
         when At_Or_After_Op       => "atOrAfter",
         when Pays_Own_Value_To_Op => "paysOwnValueTo",
         when Continues_With_Op     => "continuesWith",
         when Withdraws_Exactly_Op  => "withdrawsExactly",
         when Certificate_Is_Op | Voter_Is_Op | Proposal_Is_Op => "hasVariant",
         when Purpose_Is_Op        => "hasPurpose",
         when Consumes_Op          => "consumes",
         when Own_Reference_Op     => "ownReference",
         when Input_At_Op          => "inputAt",
         when Output_At_Op         => "outputAt",
         when Asset_Quantity_Op    => "assetQuantity",
         when Mints_Exactly_Op     => "mintsExactly");

   -----------------
   -- With_Formal --
   -----------------
   function With_Formal (Context : IR.Context_Kind; Used : Query_Set; Continuation : String; With_Stake : Boolean; Direct : Boolean := False; Spending_Only : Boolean := False; Split_Context : Boolean := False) return String is
      -----------------
      -- Decode_Node --
      -----------------
      function Decode_Node (Value, Tag : String; Fields : Field_Names; Continuation : String) return String is
        (Data_Decoding.Constructor (Value, Tag, Fields, Continuation, Direct));

      ------------
      -- Branch --
      ------------
      function Branch (Test, Yes, No : String) return String is
        (if Direct then "(case " & Test & " " & No & " " & Yes & ")"
         else "(force [(force (builtin ifThenElse)) " & Test &
         " (delay " & Yes & ") (delay " & No & ")])");

      ----------
      -- Both --
      ----------
      function Both (Left, Right : String) return String is
        (Branch (Left, Right, False_Term));

      ----------------
      -- Equal_Data --
      ----------------
      function Equal_Data (Left, Right : String) return String is
        ("[(builtin equalsData) " & Left & " " & Right & "]");

      -------------
      -- On_List --
      -------------
      function On_List (Empty, Step : String) return String is
        (if Direct then "(case cells (lam item (lam remainingCells " & Step & ")) " & Empty & ")"
         else Branch ("[(force (builtin nullList)) cells]", Empty,
                      Bind ("item", "[(force (builtin headList)) cells]", Step)));

      --  A traversal recurs only when Step evaluates its Next term. Nested
      --  walkers can reuse these binders: their input list is evaluated outside
      --  the walker's lambda, and there are no references to an outer Next.
      ----------------
      -- Apply_List --
      ----------------
      function Apply_List (Items, On_Empty, Step : String) return String is
        (Bind ("walk", "(lam recur (lam cells " &
           On_List (On_Empty, Step) & "))",
           "[walk walk " & Items & "]"));

      Rest : constant String := (if Direct then "remainingCells" else "[(force (builtin tailList)) cells]");
      Next : constant String := "[recur recur " & Rest & "]";

      -------------------
      -- Signer_Search --
      -------------------
      function Signer_Search return String is
         Step : constant String :=
           Bind ("signer", Checked_Bytes ("[(builtin unBData) item]", 28),
                 Branch ("[(builtin equalsByteString) signer keyHash]", True_Term, Next));
      begin
         return "(lam supplied " & Bind ("keyHash", Checked_Bytes ("supplied", 28),
           Apply_List ("[(builtin unListData) signerData]", False_Term, Step)) & ")";
      end Signer_Search;

      --------------------
      -- Interval_Query --
      --------------------
      function Interval_Query (Upper : Boolean) return String is
         Names : constant Field_Names :=
           (if Upper then (+"", +"bound") else (+"bound", +""));
         --  An exclusive upper bound equal to the deadline excludes it; an
         --  inclusive upper bound must precede it. A lower bound may equal it.
         Compare : constant String :=
           (if Upper then
              Branch ("[(builtin lessThanInteger) instant deadline]", True_Term,
                      Both ("[(builtin equalsInteger) instant deadline]", "isOpen"))
            else "[(builtin lessThanEqualsInteger) deadline instant]");
         Finite : constant String := Decode_Node
           ("extended", "1", (1 => +"timeData"),
            Bind ("instant", "[(builtin unIData) timeData]", Compare));
         Infinite : constant String := Branch
           (Equal_Data ("extended", Empty_0), False_Term,
            Require (Equal_Data ("extended", Empty_2), False_Term));
         Endpoint : constant String := Branch
           ("[(builtin equalsInteger) [(force (force (builtin fstPair))) " &
            "[(builtin unConstrData) extended]] " & One & "]", Finite, Infinite);
         Closed_Or_Open : constant String := Bind
           ("isOpen", Equal_Data ("closure", Empty_0),
            Require (Branch ("isOpen", True_Term, Equal_Data ("closure", Empty_1)), Endpoint));
      begin
         return "(lam deadline " & Decode_Node ("intervalData", "0", Names,
           Decode_Node ("bound", "0", (+"extended", +"closure"), Closed_Or_Open)) & ")";
      end Interval_Query;

      ------------------------
      -- Enterprise_Address --
      ------------------------
      function Enterprise_Address return String is
         Nil : constant String := "[(builtin mkNilData) (con unit ())]";
         Credential : constant String :=
           "[(builtin constrData) " & Zero &
           " [(force (builtin mkCons)) [(builtin bData) keyHash] " & Nil & "]]";
      begin
         return "[(builtin constrData) " & Zero & " [(force (builtin mkCons)) " & Credential &
           " [(force (builtin mkCons)) " & Empty_1 & " " & Nil & "]]]";
      end Enterprise_Address;

      ------------------
      -- Input_Fields --
      ------------------
      function Input_Fields
        (Names : Field_Names; Trailing : Natural; Continuation : String) return String
      is
         --  Names lists one or more leading fields. From the last named field,
         --  take its tail and skip each trailing field to check the exact arity.
         --  Share a tail only when both its head and its tail will be read.
         Suffix : Unbounded_String := +"xs";
         Term   : Unbounded_String;
      begin
         for I in 1 .. Trailing + 1 loop
            Suffix := +("[inputTail " & To_String (Suffix) & "]");
         end loop;
         Term := +Require ("[inputNull " & To_String (Suffix) & "]", Continuation);
         for I in reverse Names'Range loop
            if I < Names'Last then
               Term := +Bind ("xs", "[inputTail xs]", To_String (Term));
            end if;
            Term := +Bind (To_String (Names (I)), "[inputHead xs]", To_String (Term));
         end loop;
         return To_String (Term);
      end Input_Fields;

      -----------------------
      -- Input_Constructor --
      -----------------------
      function Input_Constructor
        (Value : String; Names : Field_Names; Trailing : Natural; Continuation : String)
         return String is
        (Bind ("xs", "[inputFields0 " & Value & "]", Input_Fields (Names, Trailing, Continuation)));

      --------------------
      -- Has_Hash_Width --
      --------------------
      function Has_Hash_Width (Value : String; Bytes : Positive) return String is
        ("[(builtin equalsInteger) [(builtin lengthOfByteString) [(builtin unBData) " &
         Value & "]] (con integer" & Bytes'Image & ")]");

      ---------------------
      -- Reference_Check --
      ---------------------
      function Reference_Check return String is
        ("(lam ref " & Input_Constructor ("ref", (+"txid", +"indexData"), 0,
           Require (Has_Hash_Width ("txid", 32),
                    "[(builtin lessThanEqualsInteger) " & Zero & " [(builtin unIData) indexData]]")) & ")");

      --------------------
      -- Credential_Tag --
      --------------------
      function Credential_Tag return String is
         Check_Kind : constant String := Branch
           ("[(builtin equalsInteger) tag " & Zero & "]", True_Term,
            "[(builtin equalsInteger) tag " & One & "]");
         Kind : constant String := Bind ("pair", "[(builtin unConstrData) credential]",
           Bind ("tag", "[inputTagOf pair]",
             Require (Check_Kind, Bind ("xs", "[inputFieldsOf pair]",
               Input_Fields ((1 => +"hashData"), 0,
                 Require (Has_Hash_Width ("hashData", 28), "tag"))))));
      begin
         return "(lam address " & Input_Constructor ("address", (1 => +"credential"), 1, Kind) & ")";
      end Credential_Tag;

      ----------------
      -- With_Input --
      ----------------
      function With_Input (Need_Value : Boolean; Continuation : String) return String is
         Fields : constant Field_Names :=
           (if Need_Value then (+"inputAddress", +"inputValue") else (1 => +"inputAddress"));
      begin
         return Input_Constructor ("item", (+"inputRef", +"resolved"), 0,
           Require ("[validRef inputRef]", Input_Constructor ("resolved", Fields, 4 - Fields'Length,
             Bind ("inputTag", "[paymentTag inputAddress]", Continuation))));
      end With_Input;

      ---------------------------
      -- With_Input_Primitives --
      ---------------------------
      function With_Input_Primitives (Continuation : String) return String is
         --  UPLC evaluates each binding once per query, outside both input
         --  walkers. Every fixed-tag input constructor uses the same tag zero.
         Fields_0 : constant String := "(lam data " &
           Bind ("pair", "[(builtin unConstrData) data]",
                 Require ("[(builtin equalsInteger) [inputTagOf pair] " & Zero & "]",
                          "[inputFieldsOf pair]")) & ")";
      begin
         return Bind ("inputHead", "(force (builtin headList))",
           Bind ("inputTail", "(force (builtin tailList))",
             Bind ("inputNull", "(force (builtin nullList))",
               Bind ("inputTagOf", "(force (force (builtin fstPair)))",
                 Bind ("inputFieldsOf", "(force (force (builtin sndPair)))",
                   Bind ("inputFields0", Fields_0, Continuation))))));
      end With_Input_Primitives;

      -------------------------
      -- Continuation_Search --
      -------------------------
      function Continuation_Search return String is
         Same_Address : constant String := Equal_Data ("destination", "inputAddress");
         Unique : constant String := Decode_Node ("item", "0", (+"destination", +"", +"", +""),
           Branch (Same_Address, False_Term, Next));
         Inline : constant String := Decode_Node ("datum", "2", (1 => +"inlineData"),
           Equal_Data ("inlineData", "[(builtin iData) nextDatum]"));
         Check_Output : constant String := Decode_Node ("item", "0", (+"destination", +"value", +"datum", +""),
           Branch (Same_Address,
             Both (Equal_Data ("value", "inputValue"), Both (Inline, "[unique " & Rest & "]")), Next));
      begin
         return Decode_Node ("inputAddress", "0", (+"", +"stake"),
           Both (Equal_Data ("stake", Empty_1), Bind ("unique", "(lam rest " &
             Apply_List ("rest", True_Term, Unique) & ")",
             Apply_List ("[(builtin unListData) outputData]", False_Term, Check_Output))));
      end Continuation_Search;

      -------------------
      -- Payout_Search --
      -------------------
      function Payout_Search (Continuing : Boolean := False) return String is
         Is_Key : constant String := "[(builtin equalsInteger) inputTag " & Zero & "]";
         Is_Script : constant String := "[(builtin equalsInteger) inputTag " & One & "]";
         Is_Own : constant String := Equal_Data ("inputRef", "ownRef");

         --  The ledger translates input and output Values to canonical maps.
         --  Compare the whole Value in one enterprise output, including ADA and
         --  every asset under every policy. Unrelated outputs may follow it.
         Output_Matches : constant String := Decode_Node ("item", "0",
           (+"destination", +"outputValue", +"", +""),
           Branch (Both (Equal_Data ("destination", "expectedAddress"),
                         Equal_Data ("outputValue", "inputValue")), True_Term, Next));
         Match_Payout : constant String := Bind ("assets", "[(builtin unMapData) inputValue]",
           (if Continuing then Continuation_Search else
            Apply_List ("[(builtin unListData) outputData]", False_Term, Output_Matches)));

         --  Exactly one ordinary script input may claim this payout. Reference
         --  inputs are absent from inputData. A second script input, a missing
         --  own reference or a duplicate own reference yields Boolean False.
         Remaining_Keys : constant String := With_Input
           (Need_Value => False, Continuation => Branch (Is_Own, False_Term, Both (Is_Key, Next)));
         Matched : constant String := Both (Is_Script, Both ("[otherKeys " & Rest & "]", Match_Payout));
         Find_Own : constant String := With_Input
           (Need_Value => True, Continuation => Branch (Is_Own, Matched, Both (Is_Key, Next)));
         Scan : constant String := With_Input_Primitives (Bind
           ("validRef", Reference_Check, Bind ("paymentTag", Credential_Tag,
            Bind ("otherKeys", "(lam remaining " & Apply_List ("remaining", True_Term, Remaining_Keys) & ")",
             Require ("[validRef ownRef]", Apply_List ("[(builtin unListData) inputData]", False_Term, Find_Own))))));
      begin
         if Continuing then
            return "(lam nextDatum " & Scan & ")";
         end if;
         return "(lam supplied " & Bind ("keyHash", Checked_Bytes ("supplied", 28),
           Bind ("expectedAddress", Enterprise_Address, Scan)) & ")";
      end Payout_Search;

      ---------------------
      -- Consumes_Search --
      ---------------------
      function Consumes_Search return String is
         --  Compare the complete TxOutRef constructor. The resolved output is
         --  unrelated to identity. Only inspect input references up to the match.
         Step : constant String := Decode_Node ("item", "0", (+"inputRef", +""),
           Branch (Equal_Data (Checked_Output_Reference ("inputRef"), "seed"), True_Term, Next));
      begin
         return "(lam seed " & Apply_List ("[(builtin unListData) inputData]", False_Term, Step) & ")";
      end Consumes_Search;

      --  Keep scanning after a match so a duplicate cannot hide in the tail.
      --  Step has item, cells, seen and selected in scope. A missing required
      --  input or ADA policy fails. An absent native asset has quantity zero.
      -----------------
      -- Find_Unique --
      -----------------
      function Find_Unique (Items, Step : String; Missing : String := "(error)") return String is
        (Bind ("scan", "(lam scan (lam cells (lam seen (lam selected " &
           On_List (Branch ("seen", "selected", Missing), Step) & "))))",
           "[scan scan " & Items & " " & False_Term & " (con unit ())]"));

      Skip_Item : constant String := "[scan scan " & Rest & " seen selected]";

      ---------------
      -- Take_Item --
      ---------------
      function Take_Item (Value : String) return String is
        (Branch ("seen", "(error)", "[scan scan " & Rest & " " & True_Term & " " & Value & "]"));

      --  Pair views pass two already evaluated fields to the selector.
      --  Asset-aware outputs add a third field in Output_View.
      ---------------
      -- View_Pair --
      ---------------
      function View_Pair (Left, Right : String) return String is
        ("(lam field [field " & Left & " " & Right & "])");

      Pair_First  : constant String := "(force (force (builtin fstPair)))";
      Pair_Second : constant String := "(force (force (builtin sndPair)))";

      ---------------------
      -- Credential_View --
      ---------------------
      function Credential_View (Value : String; With_Stake : Boolean := False) return String is
         Fields : constant String := Bind ("xs", "[" & Pair_Second & " credential]",
           Bind_Fields ((1 => +"hashData"), Bind ("paymentHash", Checked_Bytes ("[(builtin unBData) hashData]", 28),
             (if With_Stake then "(lam field [field isScript paymentHash stakeView])"
              else View_Pair ("isScript", "paymentHash")))));
      begin
         return Bind ("credential", "[(builtin unConstrData) " & Value & "]",
           Bind ("tag", "[" & Pair_First & " credential]",
             Bind ("isScript", "[(builtin equalsInteger) tag " & One & "]",
               Require (Branch ("isScript", True_Term, "[(builtin equalsInteger) tag " & Zero & "]"), Fields))));
      end Credential_View;

      ------------------
      -- Address_View --
      ------------------
      function Address_View (With_Stake : Boolean) return String is
         -----------------
         -- Nonnegative --
         -----------------
         function Nonnegative (Name : String) return String is
           ("[(builtin lessThanEqualsInteger) " & Zero & " [(builtin unIData) " & Name & "]]");
         Unit : constant String := "(con unit ())";
         --  The fourth field delays a credential pair. For absent and pointer
         --  references only forcing that field is an error.
         Missing : constant String := "(lam pick [pick (con bool False) (con bool False) (con bool False) (delay (error)) (delay (error))])";
         Indirect : constant String := "(lam pick [pick (con bool True) (con bool False) (con bool True) (delay (error)) " &
           "(delay (lam select [select [(builtin unIData) slot] [(builtin unIData) transaction] [(builtin unIData) certificate]]))])";
         Direct : constant String :=
           Bind ("inlineStake", Credential_View ("stakeCredential"),
                 "(lam pick [pick (con bool True) (con bool True) (con bool False) (delay inlineStake) (delay (error))])");
         Pointer : constant String := Decode_Node ("stake", "1", (+"slot", +"transaction", +"certificate"),
           Require (Nonnegative ("slot"), Require (Nonnegative ("transaction"), Require (Nonnegative ("certificate"), (if With_Stake then Indirect else Unit)))));
         Stake : constant String := Decode_Node ("stakeOption", "0", (1 => +"stake"),
           Branch ("[(builtin equalsInteger) [" & Pair_First & " [(builtin unConstrData) stake]] " & Zero & "]",
             Decode_Node ("stake", "0", (1 => +"stakeCredential"), (if With_Stake then Direct else Credential_View ("stakeCredential"))), Pointer));
      begin
         --  Validate the complete stake before exposing any address fields.
         --  Keep the earlier two-field view unchanged when no projection needs it.
         return Decode_Node ("addressData", "0", (+"paymentCredential", +"stakeOption"),
           (if With_Stake then
               Bind ("stakeView", Branch (Equal_Data ("stakeOption", Empty_1), Missing, Stake),
                     Credential_View ("paymentCredential", True))
            else
               Bind ("checkedStake", Branch (Equal_Data ("stakeOption", Empty_1), Unit, Stake),
                     Credential_View ("paymentCredential"))));
      end Address_View;

      --------------------
      -- Output_Balance --
      --------------------
      function Output_Balance return String is
         --  In a resolved TxOut, ADA has the empty policy and the empty asset
         --  name. Its token map must be a singleton. Leave the assets under
         --  other policies untouched; their quantities do not contribute ADA.
         Ada_Coin : constant String := Bind ("token", "[(force (builtin headList)) tokens]",
           Require ("[(force (builtin nullList)) [(force (builtin tailList)) tokens]]",
             Require (Equal_Data ("[" & Pair_First & " token]", "(con data (B #))"),
               Bind ("amount", "[(builtin unIData) [" & Pair_Second & " token]]",
                 Require ("[(builtin lessThanEqualsInteger) " & Zero & " amount]", "amount")))));
         Step : constant String :=
           Bind ("width", "[(builtin lengthOfByteString) [(builtin unBData) [" & Pair_First & " item]]]",
             Bind ("tokens", "[(builtin unMapData) [" & Pair_Second & " item]]",
               Branch ("[(builtin equalsInteger) width " & Zero & "]", Take_Item (Ada_Coin),
                 Require ("[(builtin equalsInteger) width (con integer 28)]", Skip_Item))));
      begin
         return Find_Unique ("[(builtin unMapData) valueData]", Step);
      end Output_Balance;

      -----------------
      -- Output_View --
      -----------------
      function Output_View (With_Assets, With_Stake : Boolean) return String is
         --  Carry the original Value as a third field only for scripts that
         --  inspect native assets. Existing two-field output scripts keep their bytes.
         Fields : constant String := (if With_Assets then "(lam field [field address lovelace valueData])"
                                      else View_Pair ("address", "lovelace"));
      begin
         return Decode_Node ("resolved", "0", (+"addressData", +"valueData", +"", +""),
           Bind ("address", Address_View (With_Stake), Bind ("lovelace", Output_Balance, Fields)));
      end Output_View;

      --------------------
      -- Asset_Quantity --
      --------------------
      function Asset_Quantity return String is
         Value : constant String := "[output (lam address (lam lovelace (lam value value)))]";
         Key   : constant String := "[" & Pair_First & " item]";
         Item_Value : constant String := "[" & Pair_Second & " item]";
         Amount : constant String := Bind ("quantity", "[(builtin unIData) " & Item_Value & "]",
           Require ("[(builtin lessThanEqualsInteger) " & Zero & " quantity]", "quantity"));
         Name_Step : constant String := Bind ("tokenName", "[(builtin unBData) " & Key & "]",
           Require ("[(builtin lessThanEqualsInteger) [(builtin lengthOfByteString) tokenName] (con integer 32)]",
             Branch ("[(builtin equalsByteString) tokenName name]", Take_Item (Amount), Skip_Item)));
         Tokens : constant String := Find_Unique ("[(builtin unMapData) " & Item_Value & "]", Name_Step, Zero);
         Policy_Step : constant String := Branch (Equal_Data (Key, "policyData"), Take_Item (Tokens), Skip_Item);
      begin
         return "(lam output (lam policy (lam name " &
           Bind ("policyData", "[(builtin bData) " & Checked_Bytes ("policy", 28) & "]",
             Require ("[(builtin lessThanEqualsInteger) [(builtin lengthOfByteString) name] (con integer 32)]",
               Find_Unique ("[(builtin unMapData) " & Value & "]", Policy_Step, Zero))) & ")))";
      end Asset_Quantity;

      ------------------
      -- Input_Lookup --
      ------------------
      function Input_Lookup (Output : String) return String is
         Found : constant String := Bind ("output", Output, View_Pair ("inputRef", "output"));
         Step : constant String := Decode_Node ("item", "0", (+"inputRef", +"resolved"),
           Branch (Equal_Data (Checked_Output_Reference ("inputRef"), "target"), Take_Item (Found), Skip_Item));
      begin
         return "(lam target " & Find_Unique ("[(builtin unListData) inputData]", Step) & ")";
      end Input_Lookup;

      ------------------
      -- Mint_Matches --
      ------------------
      function Mint_Matches return String is
         --  Compare the entire token map for this policy against the expected
         --  singleton. Other policies can independently mint or burn in the tx.
         Expected_Map : constant String :=
           "[(builtin mapData) [(force (builtin mkCons)) [(builtin mkPairData)" &
           " [(builtin bData) assetName] [(builtin iData) quantity]]" &
           " [(builtin mkNilPairData) (con unit ())]]]";
         Policy : constant String := Checked_Bytes
           ("[(builtin unBData) [(force (force (builtin fstPair))) item]]", 28);
         Value : constant String := "[(force (force (builtin sndPair))) item]";
         Own : constant String := "[(builtin equalsByteString) policy ownPolicy]";
         --  A second entry for our policy fails even in synthetic raw contexts.
         No_More : constant String := Apply_List
           ("remaining", True_Term, Bind ("policy", Policy, Branch (Own, False_Term, Next)));
         Search : constant String := Apply_List
           ("[(builtin unMapData) mintData]", False_Term, Bind ("policy", Policy,
            Branch (Own, Both (Equal_Data (Value, "expectedMap"), "[noMore " & Rest & "]"), Next)));
         Valid_Name : constant String :=
           "[(builtin lessThanEqualsInteger) [(builtin lengthOfByteString) assetName] (con integer 32)]";
      begin
         return "(lam assetName (lam quantity " &
           Branch ("[(builtin equalsInteger) quantity " & Zero & "]", False_Term,
             Both (Valid_Name, Bind ("expectedMap", Expected_Map,
               Bind ("noMore", "(lam remaining " & No_More & ")", Search)))) & "))";
      end Mint_Matches;

      ------------------------
      -- Withdrawal_Matches --
      ------------------------
      function Withdrawal_Matches return String is
         Key : constant String := "[(force (force (builtin fstPair))) item]";
         Amount : constant String := "[(builtin unIData) [(force (force (builtin sndPair))) item]]";
         Own : constant String := Equal_Data (Key, "ownCredential");
         No_Duplicate : constant String := Apply_List ("rest", True_Term, Branch (Own, False_Term, Next));
         Found : constant String := Both ("[(builtin equalsInteger) " & Amount & " amount]", "[unique " & Rest & "]");
      begin
         return "(lam amount " & Both ("[(builtin lessThanEqualsInteger) " & Zero & " amount]",
           Bind ("unique", "(lam rest " & No_Duplicate & ")",
             Apply_List ("[(builtin unMapData) withdrawalData]", False_Term, Branch (Own, Found, Next)))) & ")";
      end Withdrawal_Matches;

      Fields : Field_Names (1 .. 16);
      Term   : Unbounded_String := +Continuation;
   begin
      --  Conway's V3 TxInfo contains 16 fields. Bind only the projections
      --  used by this entry. The query lambdas delay list walks and interval
      --  operations until the corresponding Ada call is actually evaluated.
      for Kind in Query loop
         if Used (Kind) then
            declare
               Definition : constant String :=
                 (case Kind is
                     when Signed_By_Op         => Signer_Search,
                     when Before_Deadline_Op   => Interval_Query (Upper => True),
                     when At_Or_After_Op       => Interval_Query (Upper => False),
                     when Pays_Own_Value_To_Op => Payout_Search,
                     when Continues_With_Op    => Payout_Search (Continuing => True),
                     when Withdraws_Exactly_Op  => Withdrawal_Matches,
                     when Certificate_Is_Op | Voter_Is_Op | Proposal_Is_Op =>
                        "(lam expected [(builtin equalsInteger) expected variantTag])",
                     when Purpose_Is_Op => "(lam expected [(builtin equalsInteger) expected purposeTag])",
                     when Consumes_Op => Consumes_Search,
                     when Own_Reference_Op => "(delay " & Checked_Output_Reference ("ownRef") & ")",
                     when Input_At_Op =>
                        Input_Lookup ((if Used (Output_At_Op) then "[decodeOutput resolved]"
                                       else Output_View (Used (Asset_Quantity_Op), With_Stake))),
                     when Output_At_Op =>
                        "(lam index [decodeOutput " &
                          Raw_Data.Indexed_Element ("[(builtin unListData) outputData]", "index") & "])",
                     when Asset_Quantity_Op => Asset_Quantity,
                     when Mints_Exactly_Op     => Mint_Matches);
            begin
               Term := +Bind (Query_Name (Kind), Definition, To_String (Term));
            end;
         end if;
      end loop;
      if Used (Output_At_Op) then
         Fields (3) := +"outputData";
         --  Input_At and Output_At can share the same TxOut decoder.
         Term := +Bind ("decodeOutput", "(lam resolved " & Output_View (Used (Asset_Quantity_Op), With_Stake) & ")", To_String (Term));
      end if;
      if Used (Signed_By_Op) then
         Fields (9) := +"signerData";
      end if;
      if Used (Before_Deadline_Op) or else Used (At_Or_After_Op) then
         Fields (8) := +"intervalData";
      end if;
      if Used (Pays_Own_Value_To_Op) or else Used (Continues_With_Op) then
         Fields (1) := +"inputData";
         Fields (3) := +"outputData";
      elsif Used (Consumes_Op) or else Used (Input_At_Op) then
         Fields (1) := +"inputData";
      end if;
      if Used (Withdraws_Exactly_Op) then
         Fields (7) := +"withdrawalData";
      end if;
      if Used (Mints_Exactly_Op) then
         Fields (5) := +"mintData";
      end if;
      if Context = Raw_Transaction then
         for I in Fields'Range loop
            Fields (I) := +"field" & Ada.Strings.Fixed.Trim (Integer'Image (I - 1), Ada.Strings.Both);
         end loop;
         Term := +Decode_Node ("txInfo", "0", Fields, To_String (Term));
         if Split_Context then
            --  The wrapper has already validated tag 0 and exactly three
            --  fields. Still validate the purpose and all 16 TxInfo fields.
            return "(lam txInfo (lam field16 (lam purposeInfo " &
              Bind ("field17", "purposeInfo",
                    Script_Info.With_Purpose (Multi, To_String (Term), Direct, Spending_Only)) & ")))";
         end if;
         return "(lam rawContext " & Decode_Node ("rawContext", "0", (+"txInfo", +"field16", +"purposeInfo"),
           Bind ("field17", "purposeInfo", Script_Info.With_Purpose (Multi, To_String (Term), Direct, Spending_Only))) & ")";
      end if;
      Term := +Decode_Node ("txInfo", "0", Fields, To_String (Term));
      if Context = Minting then
         Term := +Decode_Node ("mintingInfo", "0", (1 => +"policyData"),
           Bind ("ownPolicy", Checked_Bytes ("[(builtin unBData) policyData]", 28), To_String (Term)));
         return "(lam mintingContext " & Decode_Node ("mintingContext", "0",
           (+"txInfo", +"", +"mintingInfo"), To_String (Term)) & ")";
      end if;
      if Context in Rewarding .. Multi then
         return "(lam policyContext " & Decode_Node ("policyContext", "0",
           (+"txInfo", +"", +"purposeInfo"), Script_Info.With_Purpose (Context, To_String (Term), Direct)) & ")";
      end if;
      Term := +Decode_Node ("spendingInfo", "1", (+"ownRef", +"datumOption"),
        Decode_Node ("datumOption", "0", (1 => +""), To_String (Term)));
      return "(lam spendingContext " & Decode_Node ("spendingContext", "0",
        (+"txInfo", +"", +"spendingInfo"), To_String (Term)) & ")";
   end With_Formal;
end Compiler.Ledger_Context;
