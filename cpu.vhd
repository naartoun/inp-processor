-- cpu.vhd: Simple 8-bit CPU (BrainFuck interpreter)
-- Copyright (C) 2025 Brno University of Technology,
--                    Faculty of Information Technology
-- Author(s): Radim Kopunec <xkopunr00 AT stud.fit.vutbr.cz>
--
library ieee;
use ieee.std_logic_1164.all;
use ieee.std_logic_arith.all;
use ieee.std_logic_unsigned.all;

-- ----------------------------------------------------------------------------
--                        Entity declaration
-- ----------------------------------------------------------------------------
entity cpu is
 port (
   CLK   : in std_logic;  -- hodinovy signal
   RESET : in std_logic;  -- asynchronni reset procesoru
   EN    : in std_logic;  -- povoleni cinnosti procesoru
 
   -- synchronni pamet RAM
   DATA_ADDR  : out std_logic_vector(12 downto 0); -- adresa do pameti
   DATA_WDATA : out std_logic_vector(7 downto 0);  -- mem[DATA_ADDR] <- DATA_WDATA pokud DATA_EN='1'
   DATA_RDATA : in std_logic_vector(7 downto 0);   -- DATA_RDATA <- ram[DATA_ADDR] pokud DATA_EN='1'
   DATA_RDWR  : out std_logic;                     -- cteni (1) / zapis (0)
   DATA_EN    : out std_logic;                     -- povoleni cinnosti
   
   -- vstupni port
   IN_DATA   : in std_logic_vector(7 downto 0);    -- IN_DATA <- stav klavesnice pokud IN_VLD='1' a IN_REQ='1'
   IN_VLD    : in std_logic;                       -- data platna
   IN_REQ    : out std_logic;                      -- pozadavek na vstup data
  
   -- vystupni port
   OUT_DATA : out  std_logic_vector(7 downto 0);   -- zapisovana data
   OUT_BUSY : in std_logic;                        -- LCD je zaneprazdnen (1), nelze zapisovat
   OUT_INV  : out std_logic;                       -- pozadavek na aktivaci inverzniho zobrazeni (1)
   OUT_WE   : out std_logic;                       -- LCD <- OUT_DATA pokud OUT_WE='1' a OUT_BUSY='0'

   -- stavove signaly
   READY    : out std_logic;                       -- hodnota 1 znamena, ze byl procesor inicializovan
   DONE     : out std_logic                        -- hodnota 1 znamena, ze procesor ukoncil vykonavani programu (narazil na instrukci halt)
 );
end cpu;


-- ----------------------------------------------------------------------------
--                      Architecture declaration
-- ----------------------------------------------------------------------------
architecture behavioral of cpu is
  -- Program counter PC
  signal pc_reg : std_logic_vector(12 downto 0);
  signal pc_inc : std_logic;
  signal pc_dec : std_logic;
  
  -- Memory pointer PTR
  signal ptr_reg : std_logic_vector(12 downto 0);
  signal ptr_inc : std_logic;
  signal ptr_dec : std_logic;

  -- Counter CNT
  signal cnt_reg    : std_logic_vector(7 downto 0);
  signal cnt_inc    : std_logic;
  signal cnt_dec    : std_logic;
  signal cnt_zero   : std_logic;
  signal cnt_load_1 : std_logic;

  -- Mux signals
  signal mx1_sel : std_logic;
  signal mx2_sel : std_logic_vector(2 downto 0);

  -- Helper signal for hex nums
  signal v_nibble : std_logic_vector(3 downto 0);

  -- FSM states
  type fsm_state is (sidle, sreadptr, ssearchat, sfetch, sdecode,
    snop, sincptr, sdecptr, sincmem0, sincmem1, sdecmem0, sdecmem1,
    swhilebeg0, swhilebeg1, swhilebeg2, swhilebeg3, swhilebeg4,
    swhileend0, swhileend1, swhileend2, swhileend3, swhileend4,
    sdobeg, sdoend0, sdoend1, sdoend2, sdoend3, sdoend4,
    sprint0, sprint1, sstore0, sstore1, swritehex, shalt);
  signal pstate : fsm_state;
  signal nstate : fsm_state;

begin

  -- Program counter PC
  pc_cntr : process (RESET, CLK)
  begin
    if (RESET = '1') then
      pc_reg <= (others => '0');
    elsif (CLK'event) and (CLK = '1') then
      if (pc_inc = '1') then
        pc_reg <= pc_reg + 1;
      elsif (pc_dec = '1') then
        pc_reg <= pc_reg - 1;
      end if;
    end if;
  end process;

  -- Memory pointer PTR
  ptr_cntr : process (RESET, CLK)
  begin
    if (RESET = '1') then
      ptr_reg <= (others => '0');
    elsif (CLK'event) and (CLK = '1') then
      if (ptr_inc = '1') then
        -- Overflow control
        if (ptr_reg = "1111111111111") then
          ptr_reg <= (others => '0');
        else
          ptr_reg <= ptr_reg + 1;
        end if;
      elsif (ptr_dec = '1') then
        if (ptr_reg = "0000000000000") then
          ptr_reg <= "1111111111111";
        else
          ptr_reg <= ptr_reg - 1;
        end if;
      end if;
    end if;
  end process;

  -- Counter CNT
  cnt_cntr : process (RESET, CLK)
  begin
    if (RESET = '1') then
      cnt_reg <= (others => '0');
    elsif (CLK'event) and (CLK = '1') then
      if (cnt_inc = '1') then
        cnt_reg <= cnt_reg + 1;
      elsif (cnt_dec = '1') then
        cnt_reg <= cnt_reg - 1;
      elsif (cnt_load_1 = '1') then
        cnt_reg <= X"01";
      end if;
    end if;
  end process;

  -- Comparator for CNT
  cnt_comparator: process (cnt_reg)
  begin
      if cnt_reg = "00000000" then
        cnt_zero <= '1';
      else
        cnt_zero <= '0';
      end if;
  end process;

  -- Multiplexor MX1
  mx1_mux : process (pc_reg, ptr_reg, mx1_sel)
  begin
    if (mx1_sel = '1') then
      DATA_ADDR <= ptr_reg;
    else
      DATA_ADDR <= pc_reg;
    end if;
  end process;

  -- Multiplexor MX2
  mx2_mux : process (IN_DATA, DATA_RDATA, mx2_sel, v_nibble)
  begin
    case mx2_sel is
      when "000"  => DATA_WDATA <= IN_DATA;
      when "001"  => DATA_WDATA <= DATA_RDATA;
      when "010"  => DATA_WDATA <= DATA_RDATA - 1;
      when "011"  => DATA_WDATA <= DATA_RDATA + 1;
      when "100"  => DATA_WDATA <= v_nibble & "0000";
      when others => null;
    end case;
  end process;

  -- Calculating correct value for 0-9, A-F
  v_nibble_calc : process (DATA_RDATA)
  begin
    if (DATA_RDATA >= X"30" and DATA_RDATA <= X"39") then
      v_nibble <= DATA_RDATA(3 downto 0);     -- 0-9
    elsif (DATA_RDATA >= X"41" and DATA_RDATA <= X"46") then
      v_nibble <= DATA_RDATA(3 downto 0) + 9; -- A-F
    else
      v_nibble <= (others => '0');
    end if;
  end process;



  -- FSM LOGIC

  -- Present state register
  fsm_pstate_reg : process (RESET, CLK)
  begin
    if (RESET = '1') then
      pstate <= sidle;
    elsif (CLK'event) and (CLK = '1') then
      if (EN = '1') then
        pstate <= nstate;
      end if;
    end if;
  end process;

  -- Next state combinatorial logic
  fsm_nstate_logic : process (pstate, cnt_zero, OUT_BUSY, IN_VLD, DATA_RDATA)
  begin
    -- Initial values
    DONE       <= '0';
    DATA_EN    <= '0';
    DATA_RDWR  <= '0';
    IN_REQ     <= '0';
    OUT_DATA   <= X"00";
    OUT_WE     <= '0';
    OUT_INV    <= '0';
    mx1_sel    <= '0';
    mx2_sel    <= "001";
    pc_inc     <= '0';  
    pc_dec     <= '0';
    ptr_inc    <= '0';
    ptr_dec    <= '0';
    cnt_inc    <= '0';
    cnt_dec    <= '0';
    cnt_load_1 <= '0';
    
    case pstate is

      -- Idle
      when sidle =>
        READY  <= '0';
        nstate <= sreadptr;

      -- Reading mem[PTR]
      when sreadptr =>
        DATA_EN   <= '1';
        mx1_sel   <= '1'; -- PTR
        DATA_RDWR <= '1'; -- read
        nstate    <= ssearchat;

      -- Searching for '@' = 0x40
      when ssearchat =>
        if (DATA_RDATA = X"40") then
          READY   <= '1';
          ptr_inc <= '1';
          nstate  <= sfetch;
        else
          ptr_inc <= '1';
          nstate  <= sreadptr;
        end if;

      -- Fetching instruction
      when sfetch =>
        DATA_EN   <= '1';
        mx1_sel   <= '0'; -- PC
        DATA_RDWR <= '1'; -- read
        nstate    <= sdecode;

      -- Decoding instruction
      when sdecode =>
          case (DATA_RDATA) is
            when X"3E"  => nstate <= sincptr;    -- >
            when X"3C"  => nstate <= sdecptr;    -- <
            when X"2B"  => nstate <= sincmem0;   -- +
            when X"2D"  => nstate <= sdecmem0;   -- -
            when X"5B"  => nstate <= swhilebeg0; -- [
            when X"5D"  => nstate <= swhileend0; -- ]
            when X"28"  => nstate <= sdobeg;     -- (
            when X"29"  => nstate <= sdoend0;    -- )
            when X"2E"  => nstate <= sprint0;    -- .
            when X"2C"  => nstate <= sstore0;    -- ,
            when X"30"  => nstate <= swritehex;  -- 0
            when X"31"  => nstate <= swritehex;  -- 1
            when X"32"  => nstate <= swritehex;  -- 2
            when X"33"  => nstate <= swritehex;  -- 3
            when X"34"  => nstate <= swritehex;  -- 4
            when X"35"  => nstate <= swritehex;  -- 5
            when X"36"  => nstate <= swritehex;  -- 6
            when X"37"  => nstate <= swritehex;  -- 7
            when X"38"  => nstate <= swritehex;  -- 8
            when X"39"  => nstate <= swritehex;  -- 9
            when X"41"  => nstate <= swritehex;  -- A
            when X"42"  => nstate <= swritehex;  -- B
            when X"43"  => nstate <= swritehex;  -- C
            when X"44"  => nstate <= swritehex;  -- D
            when X"45"  => nstate <= swritehex;  -- E
            when X"46"  => nstate <= swritehex;  -- F
            when X"40"  => nstate <= shalt;      -- @
            when others => nstate <= snop;
          end case;

      -- Unrecognized character, fetching next instruction
      when snop =>
        pc_inc <= '1';
        nstate <= sfetch;

      -- Halt, end of executing program
      when shalt =>
        DONE   <= '1';
        nstate <= shalt;

      -- PTR incrementation
      when sincptr =>
        ptr_inc <= '1';
        pc_inc  <= '1';
        nstate  <= sfetch;

      -- PTR decrementation
      when sdecptr =>
        ptr_dec <= '1';
        pc_inc  <= '1';
        nstate  <= sfetch;

      -- *PTR incrementation
      when sincmem0 => -- read mem[PTR]
        DATA_EN   <= '1';
        mx1_sel   <= '1'; -- PTR
        DATA_RDWR <= '1'; -- read
        nstate    <= sincmem1;

      when sincmem1 => -- write mem[PTR]++
        DATA_EN   <= '1';
        mx1_sel   <= '1'; -- PTR
        mx2_sel   <= "011";
        DATA_RDWR <= '0'; -- write
        pc_inc    <= '1';
        nstate    <= sfetch;

      -- *PTR decrementation
      when sdecmem0 => -- read mem[PTR]
        DATA_EN   <= '1';
        mx1_sel   <= '1'; -- PTR
        DATA_RDWR <= '1'; -- read
        nstate    <= sdecmem1;

      when sdecmem1 => -- write mem[PTR]--
        DATA_EN   <= '1';
        mx1_sel   <= '1'; -- PTR
        mx2_sel   <= "010";
        DATA_RDWR <= '0'; -- write
        pc_inc    <= '1';
        nstate    <= sfetch;

      -- Printing mem[PTR]
      when sprint0 =>
        if (OUT_BUSY = '0') then
          DATA_EN   <= '1';
          mx1_sel   <= '1'; -- PTR
          DATA_RDWR <= '1'; -- read
          nstate    <= sprint1;
        else
          nstate    <= sprint0;
        end if;

      when sprint1 =>
        OUT_WE   <= '1';
        OUT_DATA <= DATA_RDATA;
        OUT_INV  <= '0';
        pc_inc   <= '1';
        nstate   <= sfetch;

      -- Storing value to mem[PTR]
      when sstore0 =>
        IN_REQ <= '1';
        if (IN_VLD = '1') then
          nstate <= sstore1;
        else
          nstate <= sstore0;
        end if;

      when sstore1 =>
        DATA_EN   <= '1';
        mx1_sel   <= '1'; -- PTR
        mx2_sel   <= "000";
        DATA_RDWR <= '0'; -- write
        pc_inc    <= '1';
        nstate    <= sfetch;

      -- Writing hex num to mem[PTR]
      when swritehex =>
        DATA_EN   <= '1';
        mx1_sel   <= '1'; -- PTR
        mx2_sel   <= "100";
        DATA_RDWR <= '0'; -- write
        pc_inc    <= '1';
        nstate    <= sfetch;

      -- While loop beginning '['
      when swhilebeg0 => -- read mem[PTR]
        DATA_EN   <= '1';
        mx1_sel   <= '1'; -- PTR
        DATA_RDWR <= '1'; -- read
        pc_inc    <= '1';
        nstate    <= swhilebeg1;

      when swhilebeg1 => -- check for 0 value
        if (DATA_RDATA = X"00") then
          cnt_load_1 <= '1';
          nstate     <= swhilebeg2;
        else
          nstate     <= sfetch;
        end if;

      when swhilebeg2 => -- read mem[PC]
        DATA_EN   <= '1';
        mx1_sel   <= '0'; -- PC
        DATA_RDWR <= '1'; -- read
        nstate    <= swhilebeg3;
        
      when swhilebeg3 => -- check for '[' or ']'
        if (DATA_RDATA = X"5B") then
          cnt_inc <= '1'; -- [
        elsif (DATA_RDATA = X"5D") then
          cnt_dec <= '1'; -- ]
        end if;
        nstate <= swhilebeg4;

      when swhilebeg4 => -- repeating swhilebeg2 while CNT != 0
        pc_inc <= '1';
        if (cnt_zero = '1') then
          nstate <= sfetch;
        else
          nstate <= swhilebeg2;
        end if;

      -- While loop ending ']'
      when swhileend0 => -- read mem[PTR]
        DATA_EN   <= '1';
        mx1_sel   <= '1'; -- PTR
        DATA_RDWR <= '1'; -- read
        nstate    <= swhileend1;

      when swhileend1 => -- check for 0 value
        if (DATA_RDATA = X"00") then
          pc_inc     <= '1';
          nstate     <= sfetch;
        else
          cnt_load_1 <= '1';
          pc_dec     <= '1';
          nstate     <= swhileend2;
        end if;

      when swhileend2 => -- read mem[PC]
        DATA_EN   <= '1';
        mx1_sel   <= '0'; -- PC
        DATA_RDWR <= '1'; -- read
        nstate    <= swhileend3;

      when swhileend3 => -- check for '[' or ']'
        if (DATA_RDATA = X"5B") then
          cnt_dec <= '1'; -- [
        elsif (DATA_RDATA = X"5D") then
          cnt_inc <= '1'; -- ]
        end if;
        nstate <= swhileend4;

      when swhileend4 => -- repeating swhileend2 while CNT != 0
        if (cnt_zero = '1') then
          pc_inc <= '1';
          nstate <= sfetch;
        else
          pc_dec <= '1';
          nstate <= swhileend2;
        end if;

      -- Do while beginning '('
      when sdobeg =>
        pc_inc <= '1';
        nstate <= sfetch;

      -- Do while ending ')'
      when sdoend0 => -- read mem[PTR]
        DATA_EN   <= '1';
        mx1_sel   <= '1'; -- PTR
        DATA_RDWR <= '1'; -- read
        nstate    <= sdoend1;

      when sdoend1 => -- check for 0 value
        if (DATA_RDATA = X"00") then
          pc_inc     <= '1';
          nstate     <= sfetch;
        else
          cnt_load_1 <= '1';
          pc_dec     <= '1';
          nstate     <= sdoend2;
        end if;

      when sdoend2 => -- read mem[PC]
        DATA_EN   <= '1';
        mx1_sel   <= '0'; -- PC
        DATA_RDWR <= '1'; -- read
        nstate    <= sdoend3;

      when sdoend3 => -- check for '(' or ')'
        if (DATA_RDATA = X"28") then
          cnt_dec <= '1'; -- (
        elsif (DATA_RDATA = X"29") then
          cnt_inc <= '1'; -- )
        end if;
        nstate <= sdoend4;

      when sdoend4 => -- repeating sdoend2 while CNT != 0
        if (cnt_zero = '1') then
          pc_inc <= '1';
          nstate <= sfetch;
        else
          pc_dec <= '1';
          nstate <= sdoend2;
        end if;
      
      when others =>
        nstate <= sidle;

    end case;

  end process;

end behavioral;
