--  SPDX-License-Identifier: Apache-2.0
--  Unit: Spark_Cardano_Ada (body)
--  Abstract: Reads GNAT-checked Ada source and writes UPLC for a function or a
--    Plutus V3 spending or minting script, optionally with spending wire metadata.

with Ada.Command_Line;
with Ada.Directories;
with Ada.Exceptions;
with Ada.Streams.Stream_IO;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Text_IO;
with Compiler.Frontend;
with Compiler.IR;
with Compiler.Lowering;
with Compiler.Minting;
with M2_Spending;

--  The public driver supplies the snapshot that passed its GNAT legality check.
-----------------------
-- Spark_Cardano_Ada --
-----------------------
procedure Spark_Cardano_Ada is
   Spec_Path : Unbounded_String;
   type Target_Kind is (Raw_UPLC, Spending, Minting, Blueprint);
   Target : Target_Kind := Raw_UPLC;
   Parameters : Compiler.IR.Literal_Vectors.Vector;
   Form       : Compiler.Minting.Parameter_Form := Compiler.Minting.Inline_Bytes;
   Metadata   : aliased Unbounded_String;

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
      use type Compiler.Minting.Parameter_Form;
   begin
      while I <= Ada.Command_Line.Argument_Count loop
         if Ada.Command_Line.Argument (I) = "--plutus-v3-spending" and then Target = Raw_UPLC then
            Target := Spending;
         elsif Ada.Command_Line.Argument (I) = "--cip57" and then Target = Raw_UPLC then
            Target := Blueprint;
         elsif Ada.Command_Line.Argument (I) = "--plutus-v3-minting" and then Target = Raw_UPLC then
            Target := Minting;
         elsif Ada.Command_Line.Argument (I) in "--param-bytes" | "--param-data-bytes"
           and then I < Ada.Command_Line.Argument_Count
         then
            declare
               F : constant Compiler.Minting.Parameter_Form :=
                 (if Ada.Command_Line.Argument (I) = "--param-data-bytes" then Compiler.Minting.Plutus_Data
                  else Compiler.Minting.Inline_Bytes);
            begin
               if not Parameters.Is_Empty and then F /= Form then
                  Fail ("choose one deployment parameter format");
                  return;
               end if;
               Form := F;
            end;
            I := I + 1;
            Parameters.Append (To_Unbounded_String (Ada.Command_Line.Argument (I)));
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
      use type Compiler.IR.Context_Kind;
   begin
      Compiler.Frontend.Parse
        (Read_Source (Path), Unit_Name (Path, ".adb"), Unit,
         (if Length (Spec_Path) = 0 then "" else Read_Source (To_String (Spec_Path))),
         (if Length (Spec_Path) = 0 then "" else Unit_Name (To_String (Spec_Path), ".ads")),
         (if Target = Blueprint then Metadata'Access else null));
      if not Compiler.IR.Valid (Unit) then
         Fail ("internal error: compiler generated invalid typed IR");
         return;
      end if;
      if not Parameters.Is_Empty and then Target /= Minting and then
        (Target /= Blueprint or else Unit.Context /= Compiler.IR.Minting)
      then
         Fail ("deployment parameters require a minting policy");
         return;
      end if;
      case Target is
         when Minting =>
            Ada.Text_IO.Put_Line (Compiler.Minting.Render (Unit, Parameters, Form));
         when Spending =>
            Ada.Text_IO.Put_Line (M2_Spending.Render (Unit));
         when Blueprint =>
            declare
               Program : constant String :=
                 (if Unit.Context = Compiler.IR.Minting then
                     Compiler.Minting.Render (Unit, Parameters, Compiler.Minting.Plutus_Data, Allow_Unapplied => True)
                  else M2_Spending.Render (Unit));
            begin
               Ada.Text_IO.Put_Line (To_String (Metadata));
               Ada.Text_IO.Put_Line (Program);
            end;
         when Raw_UPLC => Ada.Text_IO.Put_Line (Compiler.Lowering.Render (Unit));
      end case;
   end;
exception
   when E : others =>
      Fail (Ada.Exceptions.Exception_Message (E));
end Spark_Cardano_Ada;
