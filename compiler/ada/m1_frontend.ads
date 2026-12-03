with M1_IR;

package M1_Frontend is
   Source_Error : exception;

   --  GNAT checks the Ada legality of this same source snapshot before Parse.
   --  Source_Error reports its source location and the rejected subset feature.
   procedure Parse (Source, Unit_Name : String; P : out M1_IR.Program);
end M1_Frontend;
