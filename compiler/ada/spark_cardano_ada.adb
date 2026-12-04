--  SPDX-License-Identifier: Apache-2.0
--  Unit: Spark_Cardano_Ada (body)
--  Abstract: Reads GNAT-checked Ada source and writes UPLC for a function or a
--    Plutus V3 spending validator.

with Ada.Command_Line;
with Ada.Directories;
with Ada.Exceptions;
with Ada.Streams.Stream_IO;
with Ada.Text_IO;
with Compiler.Frontend;
with Compiler.IR;
with Compiler.Lowering;
with M2_Spending;

--  The public driver supplies the snapshot that passed its GNAT legality check.
-----------------------
-- Spark_Cardano_Ada --
-----------------------
procedure Spark_Cardano_Ada is
   package Files renames Ada.Streams.Stream_IO;
   use type Files.Count;
   Input : Files.File_Type;

   ----------
   -- Fail --
   ----------
   procedure Fail (Message : String) is
   begin
      Ada.Text_IO.Put_Line (Ada.Text_IO.Standard_Error, Message);
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
   end Fail;
begin
   if Ada.Command_Line.Argument_Count /= 1 and then
     (Ada.Command_Line.Argument_Count /= 2 or else
        Ada.Command_Line.Argument (2) /= "--plutus-v3-spending")
   then
      Fail ("expected a GNAT-checked source file and an optional --plutus-v3-spending");
      return;
   end if;

   declare
      Path : constant String := Ada.Command_Line.Argument (1);
      Name : constant String := Ada.Directories.Simple_Name (Path);
   begin
      if Name'Length <= 4 or else Name (Name'Last - 3 .. Name'Last) /= ".adb" then
         Fail ("expected a standalone .adb file");
         return;
      end if;
      Files.Open (Input, Files.In_File, Path);
      if Files.Size (Input) >= Files.Count (Integer'Last) then
         Fail ("source exceeds compiler indexing range");
         Files.Close (Input);
         return;
      end if;
      declare
         Source : String (1 .. Natural (Files.Size (Input)));
         Unit   : Compiler.IR.Program;
      begin
         String'Read (Files.Stream (Input), Source);
         Files.Close (Input);
         Compiler.Frontend.Parse (Source, Name (Name'First .. Name'Last - 4), Unit);
         if not Compiler.IR.Valid (Unit) then
            Fail ("internal error: compiler generated invalid typed IR");
            return;
         end if;
         if Ada.Command_Line.Argument_Count = 2 then
            Ada.Text_IO.Put_Line (M2_Spending.Render (Unit));
         else
            Ada.Text_IO.Put_Line (Compiler.Lowering.Render (Unit));
         end if;
      end;
   end;
exception
   when E : others =>
      if Files.Is_Open (Input) then
         Files.Close (Input);
      end if;
      Fail (Ada.Exceptions.Exception_Message (E));
end Spark_Cardano_Ada;
