//============================================================================
// eth_mac_tx.v
// Ethernet MAC 송신기 (CRC 사전 계산 방식)
//
// 1단계: AXI-Stream으로 프레임 수신 + CRC 동시 계산
// 2단계: Preamble + SFD + 버퍼 데이터 + 저장된 FCS 출력
//
// CRC를 수신 단계에서 완료하여 송신 시 파이프라인 지연 문제를 제거.
// frame_buf는 조합 읽기 (distributed RAM) 사용.
//============================================================================

`timescale 1ns / 1ps

module eth_mac_tx (
    input  wire        clk_125m,
    input  wire        rst,
    // AXI-Stream 입력
    input  wire [7:0]  tx_data,
    input  wire        tx_valid,
    input  wire        tx_sof,
    input  wire        tx_eof,
    output reg         tx_ready,
    // GMII TX 출력
    output reg  [7:0]  gmii_txd,
    output reg         gmii_tx_en,
    output reg         gmii_tx_er
);

    //------------------------------------------------------------------------
    // 상수
    //------------------------------------------------------------------------
    localparam PREAMBLE_BYTES = 4'd7;
    localparam MIN_FRAME      = 11'd60;
    localparam IPG_BYTES      = 4'd12;
    localparam BUF_AW         = 11;

    //------------------------------------------------------------------------
    // 상태 정의
    //------------------------------------------------------------------------
    localparam [3:0] S_IDLE      = 4'd0;
    localparam [3:0] S_CRC_BYTE0 = 4'd1;  // byte0 CRC 처리 (1사이클)
    localparam [3:0] S_RX_FRAME  = 4'd2;
    localparam [3:0] S_PREAMBLE  = 4'd3;
    localparam [3:0] S_SFD       = 4'd4;
    localparam [3:0] S_PAYLOAD   = 4'd5;
    localparam [3:0] S_PAD       = 4'd6;
    localparam [3:0] S_FCS       = 4'd7;
    localparam [3:0] S_IPG       = 4'd8;

    reg [3:0] state;

    //------------------------------------------------------------------------
    // 프레임 버퍼 (레지스터 배열 — 합성 최적화 방지)
    //------------------------------------------------------------------------
    (* ram_style = "distributed" *) reg [7:0] frame_buf [0:2047];
    reg [BUF_AW-1:0] wr_ptr;
    reg [BUF_AW-1:0] rd_ptr;
    reg [BUF_AW-1:0] frame_len;

    //------------------------------------------------------------------------
    // CRC-32 (수신 중 계산)
    //------------------------------------------------------------------------
    reg        crc_init;
    reg        crc_valid;
    reg [7:0]  crc_data;
    wire [31:0] crc_out;
    wire [31:0] crc_next;

    crc32 u_crc32 (
        .clk      (clk_125m),
        .rst      (rst),
        .init     (crc_init),
        .valid    (crc_valid),
        .data     (crc_data),
        .crc_out  (crc_out),
        .crc_next (crc_next)
    );

    //------------------------------------------------------------------------
    // 사전 계산된 FCS (수신 완료 시 저장)
    //------------------------------------------------------------------------
    reg [31:0] stored_fcs;

    //------------------------------------------------------------------------
    // 카운터
    //------------------------------------------------------------------------
    reg [3:0]          cnt;
    reg [BUF_AW-1:0]  pad_cnt;
    reg [1:0]          fcs_idx;

    //------------------------------------------------------------------------
    // 패딩용 CRC 추가 계산 상태
    //------------------------------------------------------------------------
    reg                padding_crc_done;
    reg [BUF_AW-1:0]  pad_crc_cnt;

    //------------------------------------------------------------------------
    // 메인 FSM
    //------------------------------------------------------------------------
    always @(posedge clk_125m) begin
        if (rst) begin
            state          <= S_IDLE;
            wr_ptr         <= {BUF_AW{1'b0}};
            rd_ptr         <= {BUF_AW{1'b0}};
            frame_len      <= {BUF_AW{1'b0}};
            cnt            <= 4'd0;
            pad_cnt        <= {BUF_AW{1'b0}};
            fcs_idx        <= 2'd0;
            stored_fcs     <= 32'd0;
            crc_init       <= 1'b0;
            crc_valid      <= 1'b0;
            crc_data       <= 8'd0;
            tx_ready       <= 1'b0;
            gmii_txd       <= 8'd0;
            gmii_tx_en     <= 1'b0;
            gmii_tx_er     <= 1'b0;
            padding_crc_done <= 1'b0;
            pad_crc_cnt    <= {BUF_AW{1'b0}};
        end else begin
            // 기본값
            crc_init  <= 1'b0;
            crc_valid <= 1'b0;
            crc_data  <= 8'd0;

            case (state)
                //------------------------------------------------------------
                // IDLE: SOF 대기
                //------------------------------------------------------------
                S_IDLE: begin
                    gmii_txd   <= 8'd0;
                    gmii_tx_en <= 1'b0;
                    gmii_tx_er <= 1'b0;
                    tx_ready   <= 1'b1;
                    wr_ptr     <= {BUF_AW{1'b0}};
                    frame_len  <= {BUF_AW{1'b0}};

                    if (tx_valid && tx_sof) begin
                        frame_buf[0] <= tx_data;
                        wr_ptr       <= {{(BUF_AW-1){1'b0}}, 1'b1};
                        // CRC init + byte0 동시 처리 (stall 제거)
                        crc_init     <= 1'b1;
                        crc_valid    <= 1'b1;
                        crc_data     <= tx_data;
                        // tx_ready 유지 (stall 없음!)
                        state        <= S_RX_FRAME;
                    end
                end

                //------------------------------------------------------------
                // RX_FRAME: 프레임 수신 + CRC 동시 계산
                //------------------------------------------------------------
                S_RX_FRAME: begin
                    tx_ready <= 1'b1;

                    if (tx_valid) begin
                        frame_buf[wr_ptr] <= tx_data;
                        wr_ptr <= wr_ptr + {{(BUF_AW-1){1'b0}}, 1'b1};

                        crc_valid <= 1'b1;
                        crc_data  <= tx_data;

                        if (tx_eof) begin
                            frame_len <= wr_ptr + {{(BUF_AW-1){1'b0}}, 1'b1};
                            tx_ready  <= 1'b0;
                            cnt       <= 4'd0;

                            if (wr_ptr + {{(BUF_AW-1){1'b0}}, 1'b1} >= MIN_FRAME[BUF_AW-1:0]) begin
                                padding_crc_done <= 1'b0;
                                state <= S_PREAMBLE;
                            end else begin
                                pad_crc_cnt <= wr_ptr + {{(BUF_AW-1){1'b0}}, 1'b1};
                                padding_crc_done <= 1'b0;
                                state <= S_PREAMBLE;
                            end
                        end
                    end
                end

                //------------------------------------------------------------
                // PREAMBLE: 0x55 x 7 + 패딩 CRC 계산 겸용
                //------------------------------------------------------------
                S_PREAMBLE: begin
                    gmii_txd   <= 8'h55;
                    gmii_tx_en <= 1'b1;
                    gmii_tx_er <= 1'b0;
                    tx_ready   <= 1'b0;

                    // 패딩 바이트에 대한 CRC 계산 (프리앰블 동안 백그라운드)
                    if (!padding_crc_done && frame_len < MIN_FRAME[BUF_AW-1:0]) begin
                        if (pad_crc_cnt < MIN_FRAME[BUF_AW-1:0]) begin
                            crc_valid <= 1'b1;
                            crc_data  <= 8'h00;
                            pad_crc_cnt <= pad_crc_cnt + {{(BUF_AW-1){1'b0}}, 1'b1};
                        end else begin
                            padding_crc_done <= 1'b1;
                        end
                    end

                    if (cnt == PREAMBLE_BYTES - 4'd1) begin
                        state <= S_SFD;
                    end else begin
                        cnt <= cnt + 4'd1;
                    end
                end

                //------------------------------------------------------------
                // SFD: 0xD5 + FCS 저장
                //------------------------------------------------------------
                S_SFD: begin
                    gmii_txd   <= 8'hD5;
                    gmii_tx_en <= 1'b1;
                    gmii_tx_er <= 1'b0;
                    tx_ready   <= 1'b0;

                    // 패딩 CRC 계속 (필요한 경우)
                    if (!padding_crc_done && frame_len < MIN_FRAME[BUF_AW-1:0]) begin
                        if (pad_crc_cnt < MIN_FRAME[BUF_AW-1:0]) begin
                            crc_valid <= 1'b1;
                            crc_data  <= 8'h00;
                            pad_crc_cnt <= pad_crc_cnt + {{(BUF_AW-1){1'b0}}, 1'b1};
                        end else begin
                            padding_crc_done <= 1'b1;
                        end
                    end

                    // FCS 저장: crc_valid가 1이면 crc_next 사용, 아니면 crc_out
                    if (crc_valid)
                        stored_fcs <= ~crc_next;
                    else
                        stored_fcs <= crc_out;

                    rd_ptr  <= {BUF_AW{1'b0}};
                    pad_cnt <= {BUF_AW{1'b0}};
                    state   <= S_PAYLOAD;
                end

                //------------------------------------------------------------
                // PAYLOAD: 버퍼 데이터 직접 출력 (조합 읽기)
                //------------------------------------------------------------
                S_PAYLOAD: begin
                    gmii_tx_en <= 1'b1;
                    gmii_tx_er <= 1'b0;

                    // 조합 읽기: 별도 레지스터 단계 없음
                    gmii_txd <= frame_buf[rd_ptr];
                    pad_cnt  <= pad_cnt + {{(BUF_AW-1){1'b0}}, 1'b1};

                    if (rd_ptr < frame_len - {{(BUF_AW-1){1'b0}}, 1'b1}) begin
                        rd_ptr <= rd_ptr + {{(BUF_AW-1){1'b0}}, 1'b1};
                    end else begin
                        // 프레임 데이터 모두 출력
                        if (pad_cnt + {{(BUF_AW-1){1'b0}}, 1'b1} < MIN_FRAME[BUF_AW-1:0])
                            state <= S_PAD;
                        else begin
                            fcs_idx <= 2'd0;
                            state   <= S_FCS;
                        end
                    end
                end

                //------------------------------------------------------------
                // PAD: 최소 프레임까지 0x00 패딩
                //------------------------------------------------------------
                S_PAD: begin
                    gmii_txd   <= 8'h00;
                    gmii_tx_en <= 1'b1;
                    gmii_tx_er <= 1'b0;
                    pad_cnt    <= pad_cnt + {{(BUF_AW-1){1'b0}}, 1'b1};

                    if (pad_cnt + {{(BUF_AW-1){1'b0}}, 1'b1} >= MIN_FRAME[BUF_AW-1:0]) begin
                        fcs_idx <= 2'd0;
                        state   <= S_FCS;
                    end
                end

                //------------------------------------------------------------
                // FCS: 사전 계산된 FCS 4바이트 출력 (LSB first)
                //------------------------------------------------------------
                S_FCS: begin
                    gmii_tx_en <= 1'b1;
                    gmii_tx_er <= 1'b0;

                    case (fcs_idx)
                        2'd0: gmii_txd <= stored_fcs[7:0];
                        2'd1: gmii_txd <= stored_fcs[15:8];
                        2'd2: gmii_txd <= stored_fcs[23:16];
                        2'd3: gmii_txd <= stored_fcs[31:24];
                    endcase

                    if (fcs_idx == 2'd3) begin
                        cnt   <= 4'd0;
                        state <= S_IPG;
                    end else begin
                        fcs_idx <= fcs_idx + 2'd1;
                    end
                end

                //------------------------------------------------------------
                // IPG: 12바이트 갭
                //------------------------------------------------------------
                S_IPG: begin
                    gmii_txd   <= 8'd0;
                    gmii_tx_en <= 1'b0;
                    gmii_tx_er <= 1'b0;

                    if (cnt == IPG_BYTES - 4'd1)
                        state <= S_IDLE;
                    else
                        cnt <= cnt + 4'd1;
                end

                default: state <= S_IDLE;
            endcase
        end
    end

endmodule
