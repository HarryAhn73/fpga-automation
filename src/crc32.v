//============================================================================
// crc32.v
// IEEE 802.3 CRC-32 계산 모듈
// 반사형 다항식: 0xEDB88320
// 8비트 병렬 계산 (LSB-first, Ethernet 표준)
// 검증: CRC32("123456789") = 0xCBF43926
//============================================================================

`timescale 1ns / 1ps

module crc32 (
    input  wire        clk,
    input  wire        rst,
    input  wire        init,        // CRC 초기화 (0xFFFFFFFF)
    input  wire        valid,       // 데이터 유효 신호
    input  wire [7:0]  data,        // 입력 데이터 (bit[0]=LSB=먼저 전송)
    output wire [31:0] crc_out,     // ~crc_reg (FCS 출력용)
    output wire [31:0] crc_next     // 다음 CRC 값 (조합 로직)
);

    reg [31:0] crc_reg;

    //------------------------------------------------------------------------
    // CRC-32 8비트 병렬 계산 (반사형 다항식 0xEDB88320, LSB-first)
    // 비트 직렬 알고리즘 8회 언롤링으로 자동 생성
    //------------------------------------------------------------------------
    function [31:0] calc_crc32;
        input [31:0] c;
        input [7:0]  d;
        reg [31:0] nxt;
    begin
        nxt[ 0] = c[2] ^ c[8] ^ d[2];
        nxt[ 1] = c[0] ^ c[3] ^ c[9] ^ d[0] ^ d[3];
        nxt[ 2] = c[0] ^ c[1] ^ c[4] ^ c[10] ^ d[0] ^ d[1] ^ d[4];
        nxt[ 3] = c[1] ^ c[2] ^ c[5] ^ c[11] ^ d[1] ^ d[2] ^ d[5];
        nxt[ 4] = c[0] ^ c[2] ^ c[3] ^ c[6] ^ c[12] ^ d[0] ^ d[2] ^ d[3] ^ d[6];
        nxt[ 5] = c[1] ^ c[3] ^ c[4] ^ c[7] ^ c[13] ^ d[1] ^ d[3] ^ d[4] ^ d[7];
        nxt[ 6] = c[4] ^ c[5] ^ c[14] ^ d[4] ^ d[5];
        nxt[ 7] = c[0] ^ c[5] ^ c[6] ^ c[15] ^ d[0] ^ d[5] ^ d[6];
        nxt[ 8] = c[1] ^ c[6] ^ c[7] ^ c[16] ^ d[1] ^ d[6] ^ d[7];
        nxt[ 9] = c[7] ^ c[17] ^ d[7];
        nxt[10] = c[2] ^ c[18] ^ d[2];
        nxt[11] = c[3] ^ c[19] ^ d[3];
        nxt[12] = c[0] ^ c[4] ^ c[20] ^ d[0] ^ d[4];
        nxt[13] = c[0] ^ c[1] ^ c[5] ^ c[21] ^ d[0] ^ d[1] ^ d[5];
        nxt[14] = c[1] ^ c[2] ^ c[6] ^ c[22] ^ d[1] ^ d[2] ^ d[6];
        nxt[15] = c[2] ^ c[3] ^ c[7] ^ c[23] ^ d[2] ^ d[3] ^ d[7];
        nxt[16] = c[0] ^ c[2] ^ c[3] ^ c[4] ^ c[24] ^ d[0] ^ d[2] ^ d[3] ^ d[4];
        nxt[17] = c[0] ^ c[1] ^ c[3] ^ c[4] ^ c[5] ^ c[25] ^ d[0] ^ d[1] ^ d[3] ^ d[4] ^ d[5];
        nxt[18] = c[0] ^ c[1] ^ c[2] ^ c[4] ^ c[5] ^ c[6] ^ c[26] ^ d[0] ^ d[1] ^ d[2] ^ d[4] ^ d[5] ^ d[6];
        nxt[19] = c[1] ^ c[2] ^ c[3] ^ c[5] ^ c[6] ^ c[7] ^ c[27] ^ d[1] ^ d[2] ^ d[3] ^ d[5] ^ d[6] ^ d[7];
        nxt[20] = c[3] ^ c[4] ^ c[6] ^ c[7] ^ c[28] ^ d[3] ^ d[4] ^ d[6] ^ d[7];
        nxt[21] = c[2] ^ c[4] ^ c[5] ^ c[7] ^ c[29] ^ d[2] ^ d[4] ^ d[5] ^ d[7];
        nxt[22] = c[2] ^ c[3] ^ c[5] ^ c[6] ^ c[30] ^ d[2] ^ d[3] ^ d[5] ^ d[6];
        nxt[23] = c[3] ^ c[4] ^ c[6] ^ c[7] ^ c[31] ^ d[3] ^ d[4] ^ d[6] ^ d[7];
        nxt[24] = c[0] ^ c[2] ^ c[4] ^ c[5] ^ c[7] ^ d[0] ^ d[2] ^ d[4] ^ d[5] ^ d[7];
        nxt[25] = c[0] ^ c[1] ^ c[2] ^ c[3] ^ c[5] ^ c[6] ^ d[0] ^ d[1] ^ d[2] ^ d[3] ^ d[5] ^ d[6];
        nxt[26] = c[0] ^ c[1] ^ c[2] ^ c[3] ^ c[4] ^ c[6] ^ c[7] ^ d[0] ^ d[1] ^ d[2] ^ d[3] ^ d[4] ^ d[6] ^ d[7];
        nxt[27] = c[1] ^ c[3] ^ c[4] ^ c[5] ^ c[7] ^ d[1] ^ d[3] ^ d[4] ^ d[5] ^ d[7];
        nxt[28] = c[0] ^ c[4] ^ c[5] ^ c[6] ^ d[0] ^ d[4] ^ d[5] ^ d[6];
        nxt[29] = c[0] ^ c[1] ^ c[5] ^ c[6] ^ c[7] ^ d[0] ^ d[1] ^ d[5] ^ d[6] ^ d[7];
        nxt[30] = c[0] ^ c[1] ^ c[6] ^ c[7] ^ d[0] ^ d[1] ^ d[6] ^ d[7];
        nxt[31] = c[1] ^ c[7] ^ d[1] ^ d[7];
        calc_crc32 = nxt;
    end
    endfunction

    assign crc_next = calc_crc32(crc_reg, data);

    // init+valid 동시 처리: 초기값(0xFFFFFFFF)에서 바로 첫 바이트 CRC
    wire [31:0] crc_init_next = calc_crc32(32'hFFFFFFFF, data);

    always @(posedge clk) begin
        if (rst)
            crc_reg <= 32'hFFFFFFFF;
        else if (init && valid)
            crc_reg <= crc_init_next;  // 초기화 + 첫 바이트 동시 처리
        else if (init)
            crc_reg <= 32'hFFFFFFFF;
        else if (valid)
            crc_reg <= crc_next;
    end

    // FCS = ~crc_reg, 바이트 순서: [7:0], [15:8], [23:16], [31:24]
    assign crc_out = ~crc_reg;

endmodule
