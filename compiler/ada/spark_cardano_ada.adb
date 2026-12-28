--  SPDX-License-Identifier: Apache-2.0
--  Unit: Spark_Cardano_Ada (body)
--  Abstract: Reads GNAT-checked Ada source and writes UPLC for a function or a
--    Plutus V3 policy, optionally exporting the checked wire metadata.

with Ada.Command_Line;
with Ada.Directories;
with Ada.Exceptions;
with Ada.Streams.Stream_IO;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Text_IO;
with Compiler.Frontend;
with Compiler.IR;
with Compiler.Lowering;
with Ada.Characters.Handling;
with Compiler.Policy_Wrappers;
with M2_Spending;

--  The public driver supplies the snapshot that passed its GNAT legality check.
-----------------------
-- Spark_Cardano_Ada --
-----------------------
procedure Spark_Cardano_Ada is
   Spec_Path, Generic_Path : Unbounded_String;
   use Compiler.IR;
   Target : Context_Kind range No_Context .. Multi := No_Context;
   -----------------
   -- Target_Name --
   -----------------
   function Target_Name (Kind : Context_Kind) return String is
     ("--plutus-v3-" & Ada.Characters.Handling.To_Lower (Kind'Image));
   Parameters : Compiler.Policy_Wrappers.Parameter_Vectors.Vector;
   Form       : Compiler.Policy_Wrappers.Parameter_Form := Compiler.Policy_Wrappers.Inline_Bytes;
   type Profile is (Standard_Target, Hydra, Hydra_Release, Hydra_UPLC);
   Mode : Profile := Standard_Target;
   Blueprint  : Boolean := False;
   Direct_Bool_Case : Boolean := False;
   Metadata   : aliased Unbounded_String;
   use type Compiler.Policy_Wrappers.Parameter_Form;

   ----------
   -- Fail --
   ----------
   procedure Fail (Message : String) is
   begin
      Ada.Text_IO.Put_Line (Ada.Text_IO.Standard_Error, Message);
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
   end Fail;

   -----------------
   -- Read_Source --
   -----------------
   function Read_Source (Path : String) return String is
      package Files renames Ada.Streams.Stream_IO;
      use type Files.Count;
      Input : Files.File_Type;
   begin
      Files.Open (Input, Files.In_File, Path);
      if Files.Size (Input) >= Files.Count (Integer'Last) then
         raise Compiler.Frontend.Source_Error with "source exceeds compiler indexing range";
      end if;
      return Source : String (1 .. Natural (Files.Size (Input))) do
         String'Read (Files.Stream (Input), Source);
         Files.Close (Input);
      end return;
   end Read_Source;

   ---------------
   -- Unit_Name --
   ---------------
   function Unit_Name (Path, Extension : String) return String is
      Name : constant String := Ada.Directories.Simple_Name (Path);
   begin
      if Name'Length <= Extension'Length or else
        Name (Name'Last - Extension'Length + 1 .. Name'Last) /= Extension
      then
         raise Compiler.Frontend.Source_Error with "expected a " & Extension & " source snapshot";
      end if;
      return Name (Name'First .. Name'Last - Extension'Length);
   end Unit_Name;
begin
   if Ada.Command_Line.Argument_Count = 0 then
      Fail ("expected a GNAT-checked .adb source file");
      return;
   end if;

   declare
      I : Positive := 2;
   begin
      while I <= Ada.Command_Line.Argument_Count loop
         if not Blueprint and then Target = No_Context and then Mode = Standard_Target
           and then Ada.Command_Line.Argument (I) in "--hydra" | "--hydra-release" | "--hydra-uplc"
         then
            Target := Spending;
            Mode := (if Ada.Command_Line.Argument (I) = "--hydra" then Hydra
                     elsif Ada.Command_Line.Argument (I) = "--hydra-release" then Hydra_Release
                     else Hydra_UPLC);
         elsif not Blueprint and then Target = No_Context and then
           (for some Kind in Spending .. Multi => Ada.Command_Line.Argument (I) = Target_Name (Kind))
         then
            for Kind in Spending .. Multi loop
               if Ada.Command_Line.Argument (I) = Target_Name (Kind) then
                  Target := Kind;
                  exit;
               end if;
            end loop;
         elsif Ada.Command_Line.Argument (I) = "--direct-bool-case" then
            Direct_Bool_Case := True;
         elsif Ada.Command_Line.Argument (I) = "--cip57" and then not Blueprint and then Target = No_Context then
            Blueprint := True;
         elsif Ada.Command_Line.Argument (I) in "--param-bytes" | "--param-data-bytes" | "--param-output-reference"
           and then I < Ada.Command_Line.Argument_Count
         then
            declare
               F : constant Compiler.Policy_Wrappers.Parameter_Form :=
                 (if Ada.Command_Line.Argument (I) = "--param-bytes" then Compiler.Policy_Wrappers.Inline_Bytes
                  else Compiler.Policy_Wrappers.Plutus_Data);
               Kind : constant Compiler.Policy_Wrappers.Argument_Kind :=
                 (if Ada.Command_Line.Argument (I) = "--param-output-reference" then Compiler.Policy_Wrappers.Output_Reference
                  else Compiler.Policy_Wrappers.Byte_String);
            begin
               if not Parameters.Is_Empty and then F /= Form then
                  Fail ("choose one deployment parameter format");
                  return;
               end if;
               Form := F;
               I := I + 1;
               Parameters.Append (Compiler.Policy_Wrappers.Deployment_Argument'
                 (Kind, To_Unbounded_String (Ada.Command_Line.Argument (I))));
            end;
         elsif Ada.Command_Line.Argument (I) = "--generic-spec" and then Length (Generic_Path) = 0
           and then I < Ada.Command_Line.Argument_Count
         then
            I := I + 1;
            Generic_Path := To_Unbounded_String (Ada.Command_Line.Argument (I));
         elsif Ada.Command_Line.Argument (I) in "--schema-spec" | "--record-spec"
           and then Length (Spec_Path) = 0
           and then I < Ada.Command_Line.Argument_Count
         then
            I := I + 1;
            Spec_Path := To_Unbounded_String (Ada.Command_Line.Argument (I));
         else
            Fail ("invalid target or incomplete compiler option");
            return;
         end if;
         I := I + 1;
      end loop;
   end;
   declare
      Path : constant String := Ada.Command_Line.Argument (1);
      Unit : Compiler.IR.Program;
   begin
      Compiler.Frontend.Parse
        (Read_Source (Path), Unit_Name (Path, ".adb"), Unit,
         (if Length (Spec_Path) = 0 then "" else Read_Source (To_String (Spec_Path))),
         (if Length (Spec_Path) = 0 then "" else Unit_Name (To_String (Spec_Path), ".ads")),
         (if Blueprint then Metadata'Access else null),
         (if Length (Generic_Path) = 0 then "" else Read_Source (To_String (Generic_Path))),
         (if Length (Generic_Path) = 0 then "" else Unit_Name (To_String (Generic_Path), ".ads")),
         Hydra => Mode /= Standard_Target);
      if not Compiler.IR.Valid (Unit) then
         Fail ("internal error: compiler generated invalid typed IR");
         return;
      end if;
      if Blueprint then
         Target := Compiler.Frontend.Blueprint_Target (Unit.Context);
      end if;
      if Direct_Bool_Case and then (Target = No_Context or else Mode /= Standard_Target) then
         Fail ("direct Boolean case requires a Plutus V3 target");
         return;
      end if;
      if Target not in Policy_Context_Kind and then not Parameters.Is_Empty then
         Fail ("deployment parameters require a redeemer-only policy");
         return;
      end if;
      declare
         Program : constant String :=
           (case Target is
               when Policy_Context_Kind =>
                  Compiler.Policy_Wrappers.Render
                    (Unit, Target, Parameters, (if Blueprint then Compiler.Policy_Wrappers.Plutus_Data else Form),
                     Allow_Unapplied => Blueprint, Direct_Bool_Case => Direct_Bool_Case),
               when Spending =>
                  (case Mode is
                      when Hydra_UPLC => "(program 1.1.0 " & Compiler.Lowering.Render_Term (Unit, Direct_Bool_Case => Direct_Bool_Case) & ")",
                      when Hydra_Release => M2_Spending.Hydra_Release (Unit, Direct_Bool_Case),
                      when others =>
                         (if Unit.Context = Raw_Transaction and then Direct_Bool_Case then
                             Compiler.Policy_Wrappers.Render
                               (Unit, Multi, Parameters, Direct_Bool_Case => True, Spending_Only => True)
                          else M2_Spending.Render (Unit, Direct_Bool_Case))),
               when No_Context => Compiler.Lowering.Render (Unit));
      begin
         if Blueprint then
            Ada.Text_IO.Put_Line (To_String (Metadata));
         end if;
         Ada.Text_IO.Put_Line (Program);
      end;
   end;
exception
   when E : others =>
      Fail (Ada.Exceptions.Exception_Message (E));
end Spark_Cardano_Ada;
