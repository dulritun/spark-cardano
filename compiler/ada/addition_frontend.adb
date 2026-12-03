package body Addition_Frontend with SPARK_Mode is
   function Is_Letter (C : Character) return Boolean is
     (C in 'A' .. 'Z' or else C in 'a' .. 'z');

   function Is_Digit (C : Character) return Boolean is (C in '0' .. '9');

   function Is_Whitespace (C : Character) return Boolean is
     (C = ' ' or else C = ASCII.HT or else C = ASCII.LF or else C = ASCII.CR);

   function Lowercase (Text : String) return String is
      Result : String (Text'Range);
   begin
      for I in Text'Range loop
         if Text (I) in 'A' .. 'Z' then
            Result (I) := Character'Val
              (Character'Pos (Text (I)) - Character'Pos ('A') + Character'Pos ('a'));
         else
            Result (I) := Text (I);
         end if;
      end loop;
      return Result;
   end Lowercase;

   procedure Parse
     (Source, Unit_Name : String;
      Accepted          : out Boolean;
      Addend            : out Natural)
   is
      function Fits return Boolean is
        (Source'First = 1 and then Source'Last in 0 .. Positive'Last - 1);
   begin
      Accepted := False;
      Addend := 0;
      --  Keep the one-past-the-end cursor representable, including empty input.
      if not Fits then
         return;
      end if;
      --  Ada format effectors can terminate a comment. Validate all characters
      --  before skipping comment text so the native and port lexers agree.
      for C of Source loop
         if C not in ' ' .. '~' and then not Is_Whitespace (C) then
            return;
         end if;
      end loop;

      declare
         subtype Position is Positive range 1 .. Source'Last + 1;
         type Span is record
            First, After : Position;
         end record;

         function Next_Token (Start : Position) return Span
           with Pre => Fits,
                Post => Next_Token'Result.First <= Next_Token'Result.After
         is
            P : Position := Start;
            First : Position;
         begin
            while P <= Source'Last loop
               pragma Loop_Variant (Increases => P);
               if Is_Whitespace (Source (P)) then
                  P := P + 1;
               elsif P < Source'Last and then Source (P) = '-'
                 and then Source (P + 1) = '-'
               then
                  P := P + 2;
                  while P <= Source'Last and then Source (P) /= ASCII.LF
                    and then Source (P) /= ASCII.CR
                  loop
                     pragma Loop_Invariant (P >= P'Loop_Entry);
                     pragma Loop_Variant (Increases => P);
                     P := P + 1;
                  end loop;
               else
                  exit;
               end if;
            end loop;
            First := P;
            if P <= Source'Last then
               P := P + 1;
               if Is_Letter (Source (First)) then
                  while P <= Source'Last and then
                    (Is_Letter (Source (P)) or else Is_Digit (Source (P))
                     or else Source (P) = '_')
                  loop
                     pragma Loop_Invariant (P > First);
                     pragma Loop_Variant (Increases => P);
                     P := P + 1;
                  end loop;
               elsif Is_Digit (Source (First)) then
                  while P <= Source'Last and then
                    (Is_Digit (Source (P)) or else Source (P) = '_')
                  loop
                     pragma Loop_Invariant (P > First);
                     pragma Loop_Variant (Increases => P);
                     P := P + 1;
                  end loop;
               end if;
            end if;
            return (First, P);
         end Next_Token;

         Current : Span := Next_Token (1);
         Matches : Boolean := True;

         function Text return String is
           (Source (Current.First .. Current.After - 1)) with Pre => Fits;

         function Is_Name return Boolean is
           (Current.First < Current.After and then Is_Letter (Source (Current.First))
            and then Lowercase (Text) not in "integer" | "boolean" | "true" | "false")
           with Pre => Fits;

         procedure Advance with Pre => Fits is
         begin
            Current := Next_Token (Current.After);
         end Advance;

         procedure Expect (Word : String) with Pre => Fits is
         begin
            if Lowercase (Text) = Word then
               Advance;
            else
               Matches := False;
            end if;
         end Expect;

         Parameter : Span;
         Value : Natural := 0;
         Digit : Natural;
         Previous_Digit : Boolean := False;
         Max_Integer : constant Natural := 2 ** 31 - 1;
      begin
         Expect ("function");
         if not Is_Name or else Lowercase (Text) /= Unit_Name then
            return;
         end if;
         Advance;
         Expect ("(");
         if not Is_Name or else Lowercase (Text) = Unit_Name then
            return;
         end if;
         Parameter := Current;
         Advance;
         Expect (":");
         if Lowercase (Text) = "in" then
            Advance;
         end if;
         Expect ("integer");
         Expect (")");
         Expect ("return");
         Expect ("integer");
         if Lowercase (Text) = "with" then
            Advance;
            Expect ("spark_mode");
         end if;
         Expect ("is");
         Expect ("begin");
         Expect ("return");
         Expect (Lowercase (Source (Parameter.First .. Parameter.After - 1)));
         Expect ("+");
         for C of Text loop
            if Is_Digit (C) then
               Digit := Character'Pos (C) - Character'Pos ('0');
               if Value > (Max_Integer - Digit) / 10 then
                  return;
               end if;
               Value := Value * 10 + Digit;
               Previous_Digit := True;
            elsif C = '_' and then Previous_Digit then
               Previous_Digit := False;
            else
               return;
            end if;
         end loop;
         if not Previous_Digit then
            return;
         end if;
         Advance;
         Expect (";");
         Expect ("end");
         if Text /= ";" then
            Expect (Unit_Name);
         end if;
         Expect (";");
         if Matches and then Current.First = Current.After then
            Accepted := True;
            Addend := Value;
         end if;
      end;
   end Parse;
end Addition_Frontend;
