package Addition_Frontend with SPARK_Mode, Pure is
   --  Source is a standalone body that GNAT has already checked for legality.
   --  Unit_Name is its filename stem. A successful parse yields the constant in
   --  the expression Parameter + Addend, with both operands of type Integer.
   procedure Parse
     (Source, Unit_Name : String;
      Accepted          : out Boolean;
      Addend            : out Natural)
     with Global => null,
          Post => (if Accepted then Addend <= 2 ** 31 - 1 else Addend = 0);
end Addition_Frontend;
