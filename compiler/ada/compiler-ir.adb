--  SPDX-License-Identifier: Apache-2.0
--  Unit: Compiler.IR (body)
--  Abstract: Passes a program's expression nodes and bindings to the SPARK
--    validator.

with Compiler.IR.Validation;

package body Compiler.IR is
   --------------
   -- Width_Of --
   --------------
   function Width_Of (P : Program; Symbol : Positive) return Byte_Width is
     (if Symbol <= P.Byte_Widths.Last_Index then P.Byte_Widths (Symbol) else -1);

   -----------------------
   -- Is_Data_Predicate --
   -----------------------
   function Is_Data_Predicate (Code : Function_Code) return Boolean is
     (Code.Parameters = 2 and then Code.Result_Type = Bool_Type
      and then Code.Symbols.Last_Index >= 2
      and then Code.Symbols (1).Typ = Data_Type and then Code.Symbols (2).Typ = Data_Type);

   -------------------------
   -- Is_Integer_Combiner --
   -------------------------
   function Is_Integer_Combiner (Code : Function_Code) return Boolean is
     (Code.Parameters = 2 and then Code.Result_Type = Ledger_Type
      and then Code.Symbols.Last_Index >= 2
      and then Code.Symbols (1).Typ = Ledger_Type and then Code.Symbols (2).Typ = Ledger_Type);

   --------------------
   -- Valid_Function --
   --------------------
   function Valid_Function
     (P : Program; Helpers : Helper_Vectors.Vector; Combiners : Validation.Combiner_Array) return Boolean is
      Nodes   : Validation.Node_Array (1 .. P.Nodes.Last_Index);
      Symbols : Validation.Binding_Array (1 .. P.Symbols.Last_Index);
      Layout  : Validation.Layout_Array (1 .. P.Layout.Last_Index);
      Calls   : Validation.Call_Array (1 .. P.Calls.Last_Index);
      Args    : Validation.Argument_Array (1 .. P.Arguments.Last_Index);
   begin
      if P.Byte_Widths.Last_Index > Symbols'Last or else
        (P.Result_Width >= 0 and then P.Result_Type /= Bytes_Type)
      then
         return False;
      end if;
      for Literal of P.Literals loop
         if not Validation.Canonical_Decimal (Ada.Strings.Unbounded.To_String (Literal)) then
            return False;
         end if;
      end loop;
      for I in Nodes'Range loop
         Nodes (I) := P.Nodes (I);
      end loop;
      for I in Args'Range loop
         Args (I) := P.Arguments (I);
      end loop;
      for I in Calls'Range loop
         declare
            Site : constant Call_Site := P.Calls (I);
         begin
            if Site.Target not in Combiners'Range or else Site.Before_First > Site.Last
              or else Site.Last > Args'Last
            then
               return False;
            end if;
            declare
               H : Function_Code renames Helpers (Site.Target).Code;
            begin
               if H.Parameters /= Site.Last - Site.Before_First then
                  return False;
               end if;
               for Offset in 1 .. H.Parameters loop
                  declare
                     Actual : constant Positive := Args (Site.Before_First + Offset);
                  begin
                     if Actual not in Nodes'Range or else Nodes (Actual).Typ /= H.Symbols (Offset).Typ then
                        return False;
                     end if;
                  end;
               end loop;
               Calls (I) := (Site.Before_First, Site.Last, H.Result_Type);
            end;
         end;
      end loop;
      for I in Symbols'Range loop
         Symbols (I) := (Typ => P.Symbols (I).Typ, Initializer => P.Symbols (I).Initializer);
         if Width_Of (P, I) >= 0 and then Symbols (I).Typ /= Bytes_Type then
            return False;
         end if;
      end loop;
      for I in Layout'Range loop
         Layout (I) := P.Layout (I);
      end loop;
      if not Validation.Valid_Layout (Layout, Symbols, P.Datum_Fields, P.Enum_Count) then
         return False;
      end if;
      return Validation.Well_Formed
        (Nodes, Symbols, P.Parameters, P.Root, P.Result_Type, P.Literals.Last_Index,
         P.Datum_Fields, P.Enum_Count, not P.Layout.Is_Empty, Calls, Args, P.Context, Combiners);
   end Valid_Function;

   -----------
   -- Valid --
   -----------
   function Valid (P : Program) return Boolean is
      Combiners : Validation.Combiner_Array (1 .. P.Helpers.Last_Index) := (others => Validation.Other);
   begin
      for I in 1 .. P.Helpers.Last_Index loop
         declare
            H : Function_Code renames P.Helpers (I).Code;
            Unit_Body : constant Program := (H with others => <>);
         begin
            if H.Enum_Count /= P.Enum_Count
              or else not Valid_Function (Unit_Body, P.Helpers, Combiners (1 .. I - 1))
            then
               return False;
            end if;
            Combiners (I) := (if Is_Integer_Combiner (H) then Validation.Reducer
                              elsif Is_Data_Predicate (H) then Validation.Predicate else Validation.Other);
         end;
      end loop;
      return Valid_Function (P, P.Helpers, Combiners);
   end Valid;
end Compiler.IR;
