with Ada.Command_Line;
with Ada.Directories;
with Ada.Exceptions;
with Ada.Streams.Stream_IO;
with Ada.Text_IO;
with Addition_Frontend;
with Addition_Lowering;

--  The public driver supplies the snapshot that passed its GNAT legality check.
procedure Spark_Cardano_Ada is
   package Files renames Ada.Streams.Stream_IO;
   use type Files.Count;
   Input : Files.File_Type;

   procedure Fail (Message : String) is
   begin
      Ada.Text_IO.Put_Line (Ada.Text_IO.Standard_Error, Message);
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
   end Fail;
begin
   if Ada.Command_Line.Argument_Count /= 1 then
      Fail ("expected one GNAT-checked source file");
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
         Source   : String (1 .. Natural (Files.Size (Input)));
         Accepted : Boolean;
         Addend   : Natural;
      begin
         String'Read (Files.Stream (Input), Source);
         Files.Close (Input);
         Addition_Frontend.Parse
           (Source, Name (Name'First .. Name'Last - 4), Accepted, Addend);
         if Accepted then
            Ada.Text_IO.Put_Line (Addition_Lowering.Render (Addend));
         else
            Fail ("unsupported by the Ada addition compiler");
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
