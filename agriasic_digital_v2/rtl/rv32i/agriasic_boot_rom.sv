// -----------------------------------------------------------------------------
// Module: agriasic_boot_rom
// Purpose:
//   Golden firmware image, synthesized as a constant table. This is what a
//   bare chip runs: with the BOOT_SEL strap low, agriasic_spi_boot copies
//   these words into the IMEM SRAM at reset and releases the core.
//
//   GENERATED FILE -- do not edit by hand.
//     source : fw/golden/agriasic_fw_golden.hex (152 words, 608 bytes)
//     sha256 : 24b6e836320d9adad0c675679092ff13bde23410db40752a14be842eacb7fc14
//     regen  : python3 fw/gen_boot_rom.py
//
// Why a table and not a memory array:
//   These are constants, so synthesis maps the case statement into gates --
//   roughly a few thousand for an image this size in 180 nm -- rather than
//   8192 storage bits. There is no clock and no reset here; the
//   copier registers the data on its way into the SRAM.
//
// Why shadow-load instead of fetching from the ROM directly:
//   The core always fetches from the IMEM SRAM, so (a) nothing is added to
//   the fetch path's timing, (b) firmware is linked once, at one address, for
//   both boot sources, and (c) IMEM stays WRITABLE after a ROM boot -- a
//   debugger can halt, patch a constant over JTAG and resume, which a
//   fetch-from-ROM arrangement could not do.
//
// Unused words read as the RV32 canonical NOP so a fetch past the image is
// defined rather than undriven.
// -----------------------------------------------------------------------------
module agriasic_boot_rom #(
  parameter int unsigned NUM_WORDS  = 256,
  // What the instantiator believes the image length is. Checked below against
  // the table actually generated into this file.
  parameter int unsigned USED_WORDS = 152
) (
  input  logic [31:0] addr_i,   // byte address; [1:0] ignored (4B aligned)
  output logic [31:0] data_o
);

  localparam int unsigned AddrLsb = 2;
  localparam int unsigned AddrMsb = $clog2(NUM_WORDS) + AddrLsb - 1;

  // Ground truth, rewritten on every regeneration alongside the table below.
  // The shell carries its own ROM_USED_WORDS; if the two ever drift, the copier
  // would load a truncated or over-long image and the chip would silently run
  // something that is not the golden image. Fail loudly instead.
  localparam int unsigned GENERATED_USED_WORDS = 152;

`ifndef SYNTHESIS
  initial
    if (USED_WORDS != GENERATED_USED_WORDS)
      $fatal(1, "agriasic_boot_rom: USED_WORDS (%0d) does not match the generated table (%0d) -- regenerate with fw/gen_boot_rom.py",
             USED_WORDS, GENERATED_USED_WORDS);
`endif

  wire [AddrMsb-AddrLsb:0] word_addr = addr_i[AddrMsb:AddrLsb];

  always_comb begin
    unique case (word_addr)
      8'd0: data_o = 32'h0A20006F;
      8'd1: data_o = 32'h09E0006F;
      8'd2: data_o = 32'h09A0006F;
      8'd3: data_o = 32'h0960006F;
      8'd4: data_o = 32'h0920006F;
      8'd5: data_o = 32'h08E0006F;
      8'd6: data_o = 32'h08A0006F;
      8'd7: data_o = 32'h0860006F;
      8'd8: data_o = 32'h0820006F;
      8'd9: data_o = 32'h07E0006F;
      8'd10: data_o = 32'h07A0006F;
      8'd11: data_o = 32'h0760006F;
      8'd12: data_o = 32'h0720006F;
      8'd13: data_o = 32'h06E0006F;
      8'd14: data_o = 32'h06A0006F;
      8'd15: data_o = 32'h0660006F;
      8'd16: data_o = 32'h0620006F;
      8'd17: data_o = 32'h05E0006F;
      8'd18: data_o = 32'h05A0006F;
      8'd19: data_o = 32'h0560006F;
      8'd20: data_o = 32'h0520006F;
      8'd21: data_o = 32'h04E0006F;
      8'd22: data_o = 32'h04A0006F;
      8'd23: data_o = 32'h0460006F;
      8'd24: data_o = 32'h0420006F;
      8'd25: data_o = 32'h03E0006F;
      8'd26: data_o = 32'h03A0006F;
      8'd27: data_o = 32'h0360006F;
      8'd28: data_o = 32'h0320006F;
      8'd29: data_o = 32'h02E0006F;
      8'd30: data_o = 32'h02A0006F;
      8'd31: data_o = 32'h0260006F;
      8'd32: data_o = 32'h00010117;
      8'd33: data_o = 32'h10010113;
      8'd34: data_o = 32'h907362C1;
      8'd35: data_o = 32'h201D3042;
      8'd36: data_o = 32'h800002B7;
      8'd37: data_o = 32'h10000313;
      8'd38: data_o = 32'h0062A023;
      8'd39: data_o = 32'h10500073;
      8'd40: data_o = 32'h02B7BFF5;
      8'd41: data_o = 32'h03138000;
      8'd42: data_o = 32'hA0232000;
      8'd43: data_o = 32'h00730062;
      8'd44: data_o = 32'hBFF51050;
      8'd45: data_o = 32'hD6227179;
      8'd46: data_o = 32'hD24AD426;
      8'd47: data_o = 32'hCC56CE52;
      8'd48: data_o = 32'hC85ECA5A;
      8'd49: data_o = 32'hC662D04E;
      8'd50: data_o = 32'hC26AC466;
      8'd51: data_o = 32'h07B7C06E;
      8'd52: data_o = 32'h07138000;
      8'd53: data_o = 32'hC3980820;
      8'd54: data_o = 32'hC3D84709;
      8'd55: data_o = 32'h800007B7;
      8'd56: data_o = 32'h0637C798;
      8'd57: data_o = 32'h07B78000;
      8'd58: data_o = 32'hCB988000;
      8'd59: data_o = 32'h47850631;
      8'd60: data_o = 32'h0EB766C1;
      8'd61: data_o = 32'h05B78000;
      8'd62: data_o = 32'h0FB78000;
      8'd63: data_o = 32'h02B78000;
      8'd64: data_o = 32'h03B78000;
      8'd65: data_o = 32'h04378000;
      8'd66: data_o = 32'h64C18000;
      8'd67: data_o = 32'hC21C6F09;
      8'd68: data_o = 32'h02068693;
      8'd69: data_o = 32'h08134701;
      8'd70: data_o = 32'h8E932000;
      8'd71: data_o = 32'h450903CE;
      8'd72: data_o = 32'h05D14905;
      8'd73: data_o = 32'h02F10FE1;
      8'd74: data_o = 32'h03438393;
      8'd75: data_o = 32'h03840413;
      8'd76: data_o = 32'h00030A37;
      8'd77: data_o = 32'h4AA114FD;
      8'd78: data_o = 32'h4B914B0D;
      8'd79: data_o = 32'h710F0F13;
      8'd80: data_o = 32'h010EA023;
      8'd81: data_o = 32'h48014989;
      8'd82: data_o = 32'h43014881;
      8'd83: data_o = 32'h0C374E01;
      8'd84: data_o = 32'h4C858000;
      8'd85: data_o = 32'h019C2023;
      8'd86: data_o = 32'h10500073;
      8'd87: data_o = 32'h0005AC03;
      8'd88: data_o = 32'h001C7C13;
      8'd89: data_o = 32'hFE0C1CE3;
      8'd90: data_o = 32'h0005AC03;
      8'd91: data_o = 32'h100C7C13;
      8'd92: data_o = 32'h0A0C1C63;
      8'd93: data_o = 32'h000FAD83;
      8'd94: data_o = 32'h0002AD03;
      8'd95: data_o = 32'h0003AC83;
      8'd96: data_o = 32'h00042C03;
      8'd97: data_o = 32'h936A9E6E;
      8'd98: data_o = 32'h986298E6;
      8'd99: data_o = 32'h09299C63;
      8'd100: data_o = 32'h02AE4E33;
      8'd101: data_o = 32'hAC03C29C;
      8'd102: data_o = 32'h419C000E;
      8'd103: data_o = 32'h7C330705;
      8'd104: data_o = 32'h07BA009C;
      8'd105: data_o = 32'h0147F7B3;
      8'd106: data_o = 32'h0187E7B3;
      8'd107: data_o = 32'h0AF6A023;
      8'd108: data_o = 32'h08068793;
      8'd109: data_o = 32'h02A34333;
      8'd110: data_o = 32'h03C6A023;
      8'd111: data_o = 32'h02A8C8B3;
      8'd112: data_o = 32'h0466A023;
      8'd113: data_o = 32'h02A84833;
      8'd114: data_o = 32'h0716A023;
      8'd115: data_o = 32'h0107A023;
      8'd116: data_o = 32'h05570C63;
      8'd117: data_o = 32'h01271463;
      8'd118: data_o = 32'hA00547A9;
      8'd119: data_o = 32'h04A70163;
      8'd120: data_o = 32'h03670C63;
      8'd121: data_o = 32'h03770763;
      8'd122: data_o = 32'h01634795;
      8'd123: data_o = 32'h479902F7;
      8'd124: data_o = 32'h00F71763;
      8'd125: data_o = 32'h87936785;
      8'd126: data_o = 32'hC21CC5A7;
      8'd127: data_o = 32'h2023A021;
      8'd128: data_o = 32'h87FA01E6;
      8'd129: data_o = 32'h08130691;
      8'd130: data_o = 32'hBF1D2100;
      8'd131: data_o = 32'h3E800793;
      8'd132: data_o = 32'h0793B7ED;
      8'd133: data_o = 32'hB7D513C0;
      8'd134: data_o = 32'h06400793;
      8'd135: data_o = 32'h0793BFF9;
      8'd136: data_o = 32'hBFE10200;
      8'd137: data_o = 32'hB7254985;
      8'd138: data_o = 32'h56FD67C1;
      8'd139: data_o = 32'h67C1C794;
      8'd140: data_o = 32'hC3944689;
      8'd141: data_o = 32'hC3D85432;
      8'd142: data_o = 32'h800007B7;
      8'd143: data_o = 32'h08000713;
      8'd144: data_o = 32'h54A2C398;
      8'd145: data_o = 32'h59825912;
      8'd146: data_o = 32'h4AE24A72;
      8'd147: data_o = 32'h4BC24B52;
      8'd148: data_o = 32'h4CA24C32;
      8'd149: data_o = 32'h4D824D12;
      8'd150: data_o = 32'h61454501;
      8'd151: data_o = 32'h00008082;
      default: data_o = 32'h0000_0013;   // RV32 NOP
    endcase
  end

endmodule
