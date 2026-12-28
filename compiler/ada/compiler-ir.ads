--  SPDX-License-Identifier: Apache-2.0
--  Unit: Compiler.IR (spec)
--  Abstract: Defines the compiler's intermediate representation (IR), the
--    typed form of an Ada function used to generate Untyped Plutus Core (UPLC).

with Ada.Containers.Vectors;
with Ada.Strings.Unbounded;

package Compiler.IR is
   type Scalar_Type is (Int_Type, Bool_Type, Ledger_Type, Enum_Type, Bytes_Type, Data_Type, Output_Reference_Type,
                        Transaction_Input_Type, Transaction_Output_Type, Address_Type);
   subtype Ledger_View is Scalar_Type range Transaction_Input_Type .. Address_Type;
   type Op_Kind is
     (Int_Literal, Bool_Literal, Big_Literal, Enum_Literal, Variable,
      Add_Op, Sub_Op, Mul_Op, Div_Op, Rem_Op, Neg_Op, Widen_Op, Narrow_Op, Not_Op,
      And_Then_Op, Or_Else_Op, Eq_Op, Ne_Op, Lt_Op, Le_Op, Gt_Op, Ge_Op,
      If_Op, Bytes_Length_Op, Ref_Id_Op, Ref_Index_Op, Input_Reference_Op, Input_Resolved_Op,
      Output_Address_Op, Output_Lovelace_Op, Address_Is_Script_Op, Address_Payment_Hash_Op, Address_Has_Stake_Op,
      Address_Has_Credential_Op, Address_Stake_Pointer_Op, Address_Stake_Script_Op, Address_Stake_Hash_Op,
      Stake_Slot_Op, Stake_Tx_Op, Stake_Cert_Op,
      SHA2_256_Op, Blake2b_224_Op, Blake2b_256_Op, Verify_Ed25519_Op, Verify_ML_DSA_44_Op, Seq_Op, Helper_Call, Find_Op, Exactly_One_Op, Fold_Integers_Op, Fold_Range_Op, Raw_Field_Op,
      Integer_Data_Op, Bytes_Data_Op, As_Integer_Op, As_Bytes_Op, Kind_Op, Tag_Op, Count_Op,
      Sum_Integers_Op, Element_Op, Field_Op, Map_Key_Op, Map_Value_Op, Has_Key_Op, Lookup_Op, Contains_Op, Quantity_Op,
      Empty_List_Op, Empty_Map_Op, Prepend_Op, Prepend_Entry_Op, Make_Constructor_Op,
      Signed_By_Op, Before_Deadline_Op, At_Or_After_Op, Pays_Own_Value_To_Op, Continues_With_Op,
      Withdraws_Exactly_Op, Certificate_Is_Op, Voter_Is_Op, Proposal_Is_Op, Purpose_Is_Op, Consumes_Op,
      Mints_Exactly_Op, Input_At_Op, Output_At_Op, Asset_Quantity_Op, Own_Reference_Op);

   --  Context queries capture the ledger context. Own_Reference has no explicit
   --  operand. Mints_Exactly takes a name and quantity. Asset_Quantity takes an
   --  output, policy and token name. The others take one operand.
   subtype Context_Query is Op_Kind range Signed_By_Op .. Own_Reference_Op;
   subtype Unary_Context_Query is Context_Query range Signed_By_Op .. Consumes_Op;
   type Context_Kind is (No_Context, Spending, Minting, Rewarding, Certifying, Voting, Proposing, Multi, Raw_Transaction);
   subtype Policy_Context_Kind is Context_Kind range Minting .. Multi;
   function Context_Type_Name (Kind : Context_Kind) return String is
     (case Kind is
         when No_Context => "",
         when Spending => "Spending_Context",
         when Minting => "Minting_Context",
         when Rewarding => "Rewarding_Context",
         when Certifying => "Certifying_Context",
         when Voting => "Voting_Context",
         when Proposing => "Proposing_Context",
         when Multi => "Multi_Context",
         when Raw_Transaction => "Cardano.Transactions.Transaction_Context");

   function Supports (Context : Context_Kind; Query : Context_Query) return Boolean is
     (case Context is
         when No_Context => False,
         when Spending => Query in Signed_By_Op .. Continues_With_Op | Input_At_Op .. Own_Reference_Op,
         when Minting => Query in Signed_By_Op | Consumes_Op | Mints_Exactly_Op | Input_At_Op .. Asset_Quantity_Op,
         when Rewarding => Query in Signed_By_Op | Withdraws_Exactly_Op,
         when Certifying => Query in Signed_By_Op | Certificate_Is_Op,
         when Voting => Query in Signed_By_Op | Voter_Is_Op,
         when Proposing => Query in Signed_By_Op | Proposal_Is_Op,
         when Multi => Query in Signed_By_Op | Purpose_Is_Op,
         when Raw_Transaction => False)
     with SPARK_Mode;

   function Query_Result (Kind : Context_Query) return Scalar_Type is
     (case Kind is
         when Input_At_Op => Transaction_Input_Type,
         when Output_At_Op => Transaction_Output_Type,
         when Asset_Quantity_Op => Ledger_Type,
         when Own_Reference_Op => Output_Reference_Type,
         when others => Bool_Type) with SPARK_Mode;

   subtype Ledger_Projection is Op_Kind range Ref_Id_Op .. Stake_Cert_Op;
   function Projection_Operand (Kind : Ledger_Projection) return Scalar_Type is
     (case Kind is
         when Ref_Id_Op | Ref_Index_Op => Output_Reference_Type,
         when Input_Reference_Op | Input_Resolved_Op => Transaction_Input_Type,
         when Output_Address_Op | Output_Lovelace_Op => Transaction_Output_Type,
         when Address_Is_Script_Op .. Stake_Cert_Op => Address_Type) with SPARK_Mode;

   function Projection_Result (Kind : Ledger_Projection) return Scalar_Type is
     (case Kind is
         when Ref_Id_Op | Address_Payment_Hash_Op | Address_Stake_Hash_Op => Bytes_Type,
         when Ref_Index_Op => Int_Type,
         when Input_Reference_Op => Output_Reference_Type,
         when Input_Resolved_Op => Transaction_Output_Type,
         when Output_Address_Op => Address_Type,
         when Output_Lovelace_Op | Stake_Slot_Op .. Stake_Cert_Op => Ledger_Type,
         when Address_Is_Script_Op | Address_Has_Stake_Op .. Address_Stake_Script_Op => Bool_Type) with SPARK_Mode;

   subtype Data_Operation is Op_Kind range Integer_Data_Op .. Make_Constructor_Op;

   --  The parser and independent IR validator enforce these same source types.

   function Data_Result (Kind : Data_Operation) return Scalar_Type is
     (case Kind is
         when Integer_Data_Op | Bytes_Data_Op | Element_Op | Field_Op | Map_Key_Op | Map_Value_Op | Lookup_Op
           | Empty_List_Op .. Make_Constructor_Op => Data_Type,
         when As_Integer_Op | Tag_Op | Sum_Integers_Op | Quantity_Op => Ledger_Type,
         when As_Bytes_Op => Bytes_Type,
         when Kind_Op | Count_Op => Int_Type,
         when Has_Key_Op | Contains_Op => Bool_Type) with SPARK_Mode;

   function Data_Arity (Kind : Data_Operation) return Natural is
     (case Kind is
         when Integer_Data_Op .. Sum_Integers_Op => 1,
         when Element_Op .. Contains_Op => 2,
         when Empty_List_Op | Empty_Map_Op => 0,
         when Prepend_Op | Make_Constructor_Op => 2,
         when Quantity_Op | Prepend_Entry_Op => 3) with SPARK_Mode;

   function Data_Operand (Kind : Data_Operation; Position : Positive) return Scalar_Type is
     (case Kind is
         when Integer_Data_Op => Ledger_Type,
         when Bytes_Data_Op => Bytes_Type,
         when Make_Constructor_Op => (if Position = 1 then Ledger_Type else Data_Type),
         when Element_Op .. Map_Value_Op => (if Position = 1 then Data_Type else Int_Type),
         when Quantity_Op => (if Position = 1 then Data_Type else Bytes_Type),
         when others => Data_Type) with SPARK_Mode;

   --  Operands refer to earlier nodes. Zero denotes an absent operand.
   --  Bool_Literal uses Value 0 or 1. Enum_Literal uses its zero-based
   --  position in the single supported enumeration. Symbol indexes the bindings for
   --  Variable, or the canonical decimal literal pool for Big_Literal.
   --  Fold_Integers_Op holds list and initial accumulator in A and B, and
   --  its statically bound combining helper index in Symbol. Fold_Range_Op
   --  holds the inclusive bounds in A and B, the seed in C, and the helper in Symbol.
   type Node is record
      Kind    : Op_Kind;
      Typ     : Scalar_Type;
      A, B, C : Natural := 0;
      Symbol  : Natural := 0;
      Value   : Integer := 0;
   end record;

   --  The dynamic containers hold parser output. Valid passes their plain
   --  node and binding data to the SPARK validator before lowering.
   type Binding is record
      Name        : Ada.Strings.Unbounded.Unbounded_String;
      Typ         : Scalar_Type;
      Initializer : Natural := 0;
   end record;

   package Node_Vectors is new Ada.Containers.Vectors (Positive, Node);
   package Binding_Vectors is new Ada.Containers.Vectors (Positive, Binding);
   subtype Byte_Width is Integer range -1 .. Integer'Last;
   package Width_Vectors is new Ada.Containers.Vectors (Positive, Byte_Width);

   --  A record or variant contains its direct children in wire order. A
   --  variant's symbol holds the discriminant. Each scalar leaf has its own
   --  symbol. When_Tag = -1 denotes a component present in every variant.
   type Layout_Kind is (Scalar_Field, Record_Field, Variant_Field);
   type Layout_Node is record
      Kind     : Layout_Kind;
      Parent   : Natural := 0;
      When_Tag : Integer := -1;
      Symbol   : Natural := 0;
   end record;
   package Layout_Vectors is new Ada.Containers.Vectors (Positive, Layout_Node);
   package Literal_Vectors is new Ada.Containers.Vectors
     (Positive, Ada.Strings.Unbounded.Unbounded_String, Ada.Strings.Unbounded."=");

   --  Each call owns a slice of actual expression IDs. A helper body can
   --  reference earlier declarations in the same package.
   type Call_Site is record
      Target, Before_First, Last : Natural;
   end record;
   package Call_Vectors is new Ada.Containers.Vectors (Positive, Call_Site);
   package Argument_Vectors is new Ada.Containers.Vectors (Positive, Positive);

   type Function_Code is tagged record
      Nodes       : Node_Vectors.Vector;
      Symbols     : Binding_Vectors.Vector;
      Literals    : Literal_Vectors.Vector;
      Calls       : Call_Vectors.Vector;
      Arguments   : Argument_Vectors.Vector;
      Parameters  : Natural := 0;
      --  All bodies share the package's nominal byte array and enumeration.
      Enum_Count  : Natural := 0;
      Byte_Widths : Width_Vectors.Vector;
      Result_Width : Byte_Width := -1;
      Result_Type : Scalar_Type := Int_Type;
      Root        : Natural := 0;
   end record;

   function Is_Data_Predicate (Code : Function_Code) return Boolean;
   function Is_Integer_Combiner (Code : Function_Code) return Boolean;

   type Helper_Definition is record
      Name : Ada.Strings.Unbounded.Unbounded_String;
      Code : Function_Code;
   end record;
   package Helper_Vectors is new Ada.Containers.Vectors (Positive, Helper_Definition);

   type Program is new Function_Code with record
      Helpers : Helper_Vectors.Vector;
      --  A record datum occupies the first Datum_Fields parameter bindings
      --  in declaration order. Zero denotes an ordinary scalar signature.
      Datum_Fields : Natural := 0;
      Layout      : Layout_Vectors.Vector;
      --  The ledger supplies the final opaque formal separately from Parameters.
      Context : Context_Kind := No_Context;
   end record;

   function Valid (P : Program) return Boolean;
   function Width_Of (P : Program; Symbol : Positive) return Byte_Width;
end Compiler.IR;
