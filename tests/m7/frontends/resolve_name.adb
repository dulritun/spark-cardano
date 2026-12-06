--  SPDX-License-Identifier: Apache-2.0
--  Unit: Resolve_Name (body)
--  Abstract: Resolve one source name using its GPR project and print the
--    declaration file and line for comparison with the SPARK frontend.

with Ada.Command_Line; use Ada.Command_Line;
with Ada.Directories;
with Ada.Strings; use Ada.Strings;
with Ada.Strings.Fixed; use Ada.Strings.Fixed;
with Ada.Text_IO; use Ada.Text_IO;
with GPR2.Options;
with GPR2.Project.Tree;
with Langkit_Support.Slocs; use Langkit_Support.Slocs;
with Libadalang.Analysis; use Libadalang.Analysis;

------------------
-- Resolve_Name --
------------------
procedure Resolve_Name is
   Options : GPR2.Options.Object;
   Project : GPR2.Project.Tree.Object;
begin
   Options.Add_Switch (GPR2.Options.P, Argument (1));
   if not Project.Load (Options, With_Runtime => True) then
      raise Program_Error with "cannot load project";
   end if;
   Project.Update_Sources;
   declare
      Context : constant Analysis_Context := Create_Context_From_Project (Project);
      Source  : constant Analysis_Unit := Context.Get_From_File (Argument (2));
      Point   : constant Source_Location :=
        (Line_Number'Value (Argument (3)), Column_Number'Value (Argument (4)));
      Decl    : constant Basic_Decl :=
        Source.Root.Lookup (Point).As_Name.P_Referenced_Decl (Imprecise_Fallback => False);
   begin
      if Source.Has_Diagnostics then
         raise Program_Error with "source has parse diagnostics";
      elsif Decl.Is_Null then
         Put_Line ("unresolved");
      else
         Put_Line (Ada.Directories.Simple_Name (Decl.Unit.Get_Filename) & ":"
                   & Trim (Decl.Sloc_Range.Start_Line'Image, Both));
      end if;
   end;
end Resolve_Name;
