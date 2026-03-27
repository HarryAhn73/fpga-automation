//============================================================================
// pkt_parser.v
// 패킷 파서 — 수신 프레임 분석 및 ARP/ICMP 라우팅
//
// CDC 전략 (v2 — 토글 핸드셰이크):
//   - 듀얼포트 BRAM: 포트A(rx_clk 쓰기), 포트B(tx_clk 읽기)
//   - 메타데이터: 토글 신호 + 2단 동기화 (1프레임씩 전달)
//============================================================================
`timescale 1ns / 1ps

module pkt_parser (
    input        rx_clk,
    input        tx_clk,
    input        rst,
    input        rx_rst,
    // MAC RX 입력 (rx_clk 도메인)
    input  [7:0] rx_data,
    input        rx_valid,
    input        rx_sof,
    input        rx_eof,
    input        rx_err,
    // ARP 출력 (tx_clk 도메인)
    output reg       arp_valid,
    output reg [7:0] arp_data,
    output reg       arp_sof,
    output reg       arp_eof,
    // ICMP 출력 (tx_clk 도메인)
    output reg       icmp_valid,
    output reg [7:0] icmp_data,
    output reg       icmp_sof,
    output reg       icmp_eof,
    // 설정
    input [47:0] local_mac,
    input [31:0] local_ip
);

    localparam BRAM_AW = 11;
    localparam TYPE_DROP = 2'd0;
    localparam TYPE_ARP  = 2'd1;
    localparam TYPE_ICMP = 2'd2;

    // =========================================================================
    // 듀얼 포트 BRAM (Xilinx 네이티브 CDC)
    // =========================================================================
    (* ram_style = "block" *) reg [7:0] frame_ram [0:2047];

    reg [BRAM_AW-1:0] wr_addr;
    reg                rx_wr_en;  // 기존 호환용 유지

    reg [BRAM_AW-1:0] rd_addr;
    reg [7:0]          rd_data;

    always @(posedge tx_clk) begin
        rd_data <= frame_ram[rd_addr];
    end

    // =========================================================================
    // RX 도메인: 프레임 수신 + 헤더 파싱 + 메타데이터 토글
    // =========================================================================
    reg               rx_active;
    reg               rx_error;
    reg [BRAM_AW-1:0] frame_start_rx;
    reg [BRAM_AW-1:0] rx_byte_cnt;
    reg [47:0]         rx_dst_mac;
    reg [15:0]         rx_ethertype;
    reg [7:0]          rx_ip_proto;

    // 메타데이터 레지스터 (rx 도메인에서 확정, tx 도메인에서 읽음)
    reg [BRAM_AW-1:0] meta_frame_start;
    reg [BRAM_AW-1:0] meta_frame_len;
    reg [1:0]          meta_pkt_type;
    // 토글 신호: 새 프레임 준비 시 반전
    reg                rx_frame_toggle;

    // BRAM 쓰기: 조합논리 enable (rx_wr_en 1사이클 지연 버그 수정)
    // SOF 사이클에서 byte[0]이 즉시 저장되도록 수정
    wire frame_wr_en = (rx_valid && rx_sof && !rx_active && !rx_rst) ||
                       (rx_active && rx_valid && !rx_rst);

    always @(posedge rx_clk) begin
        if (frame_wr_en)
            frame_ram[wr_addr] <= rx_data;
    end

    always @(posedge rx_clk) begin
        if (rx_rst) begin
            rx_active      <= 1'b0;
            rx_error       <= 1'b0;
            wr_addr        <= {BRAM_AW{1'b0}};
            frame_start_rx <= {BRAM_AW{1'b0}};
            rx_byte_cnt    <= {BRAM_AW{1'b0}};
            rx_wr_en       <= 1'b0;
            rx_dst_mac     <= 48'd0;
            rx_ethertype   <= 16'd0;
            rx_ip_proto    <= 8'd0;
            meta_frame_start <= {BRAM_AW{1'b0}};
            meta_frame_len   <= {BRAM_AW{1'b0}};
            meta_pkt_type    <= TYPE_DROP;
            rx_frame_toggle  <= 1'b0;
        end else begin
            rx_wr_en <= 1'b0;

            if (rx_err && rx_active) begin
                rx_active <= 1'b0;
                wr_addr   <= frame_start_rx;
            end else if (rx_active && rx_eof) begin
                rx_active <= 1'b0;

                // EOF 바이트도 저장
                if (rx_valid) begin
                    rx_wr_en    <= 1'b1;
                    wr_addr     <= wr_addr + {{(BRAM_AW-1){1'b0}}, 1'b1};
                    rx_byte_cnt <= rx_byte_cnt + {{(BRAM_AW-1){1'b0}}, 1'b1};
                end

                if (rx_error) begin
                    wr_addr <= frame_start_rx;
                end else if (rx_dst_mac == 48'hFFFFFFFFFFFF ||
                             rx_dst_mac == local_mac) begin
                    if (rx_ethertype == 16'h0806) begin
                        // ARP 프레임 — 메타데이터 확정 + 토글
                        meta_frame_start <= frame_start_rx;
                        meta_frame_len   <= rx_byte_cnt + {{(BRAM_AW-1){1'b0}}, 1'b1};
                        meta_pkt_type    <= TYPE_ARP;
                        rx_frame_toggle  <= ~rx_frame_toggle;
                    end else if (rx_ethertype == 16'h0800 &&
                                 rx_ip_proto == 8'h01) begin
                        meta_frame_start <= frame_start_rx;
                        meta_frame_len   <= rx_byte_cnt + {{(BRAM_AW-1){1'b0}}, 1'b1};
                        meta_pkt_type    <= TYPE_ICMP;
                        rx_frame_toggle  <= ~rx_frame_toggle;
                    end else begin
                        wr_addr <= frame_start_rx;
                    end
                end else begin
                    wr_addr <= frame_start_rx;
                end

            end else if (rx_valid && rx_sof && !rx_active) begin
                rx_active      <= 1'b1;
                rx_error       <= 1'b0;
                rx_byte_cnt    <= {{(BRAM_AW-1){1'b0}}, 1'b1};
                frame_start_rx <= wr_addr;
                rx_wr_en       <= 1'b1;
                rx_dst_mac[47:40] <= rx_data;
                wr_addr <= wr_addr + {{(BRAM_AW-1){1'b0}}, 1'b1};

            end else if (rx_active && rx_valid) begin
                if (rx_err) rx_error <= 1'b1;
                rx_wr_en <= 1'b1;
                wr_addr  <= wr_addr + {{(BRAM_AW-1){1'b0}}, 1'b1};

                case (rx_byte_cnt)
                    11'd1:  rx_dst_mac[39:32] <= rx_data;
                    11'd2:  rx_dst_mac[31:24] <= rx_data;
                    11'd3:  rx_dst_mac[23:16] <= rx_data;
                    11'd4:  rx_dst_mac[15:8]  <= rx_data;
                    11'd5:  rx_dst_mac[7:0]   <= rx_data;
                    11'd12: rx_ethertype[15:8] <= rx_data;
                    11'd13: rx_ethertype[7:0]  <= rx_data;
                    11'd23: rx_ip_proto        <= rx_data;
                    default: ;
                endcase

                rx_byte_cnt <= rx_byte_cnt + {{(BRAM_AW-1){1'b0}}, 1'b1};
            end
        end
    end

    // =========================================================================
    // CDC: 토글 신호 2단 동기화 (rx_clk → tx_clk)
    // =========================================================================
    (* ASYNC_REG = "TRUE" *) reg [1:0] toggle_sync;
    reg toggle_prev;

    always @(posedge tx_clk) begin
        if (rst) begin
            toggle_sync <= 2'b00;
            toggle_prev <= 1'b0;
        end else begin
            toggle_sync <= {toggle_sync[0], rx_frame_toggle};
            toggle_prev <= toggle_sync[1];
        end
    end

    wire new_frame_avail = (toggle_sync[1] != toggle_prev);

    // =========================================================================
    // TX 도메인: BRAM 읽기 → ARP/ICMP 라우팅
    // =========================================================================
    localparam TX_IDLE   = 3'd0;
    localparam TX_LATCH  = 3'd1;
    localparam TX_WAIT   = 3'd2;
    localparam TX_OUTPUT = 3'd3;
    localparam TX_GAP    = 3'd4;

    reg [2:0]          tx_state;
    reg [BRAM_AW-1:0]  tx_frame_start;
    reg [BRAM_AW-1:0]  tx_frame_len;
    reg [1:0]          tx_pkt_type;
    reg [BRAM_AW-1:0]  tx_byte_cnt;
    reg [3:0]          tx_gap_cnt;

    always @(posedge tx_clk) begin
        if (rst) begin
            tx_state       <= TX_IDLE;
            tx_frame_start <= {BRAM_AW{1'b0}};
            tx_frame_len   <= {BRAM_AW{1'b0}};
            tx_pkt_type    <= TYPE_DROP;
            tx_byte_cnt    <= {BRAM_AW{1'b0}};
            tx_gap_cnt     <= 4'd0;
            rd_addr        <= {BRAM_AW{1'b0}};
            arp_valid      <= 1'b0;
            arp_data       <= 8'd0;
            arp_sof        <= 1'b0;
            arp_eof        <= 1'b0;
            icmp_valid     <= 1'b0;
            icmp_data      <= 8'd0;
            icmp_sof       <= 1'b0;
            icmp_eof       <= 1'b0;
        end else begin
            arp_valid  <= 1'b0;
            arp_sof    <= 1'b0;
            arp_eof    <= 1'b0;
            icmp_valid <= 1'b0;
            icmp_sof   <= 1'b0;
            icmp_eof   <= 1'b0;

            case (tx_state)
                TX_IDLE: begin
                    if (new_frame_avail) begin
                        // 메타데이터 래치 (rx 도메인에서 확정, 토글 후 안정)
                        tx_frame_start <= meta_frame_start;
                        tx_frame_len   <= meta_frame_len;
                        tx_pkt_type    <= meta_pkt_type;
                        tx_state       <= TX_LATCH;
                    end
                end

                TX_LATCH: begin
                    // BRAM 읽기 시작 (첫 바이트 주소)
                    rd_addr     <= tx_frame_start;
                    tx_byte_cnt <= {BRAM_AW{1'b0}};
                    tx_state    <= TX_WAIT;
                end

                TX_WAIT: begin
                    // BRAM 1사이클 읽기 레이턴시
                    rd_addr  <= tx_frame_start + {{(BRAM_AW-1){1'b0}}, 1'b1};
                    tx_state <= TX_OUTPUT;
                end

                TX_OUTPUT: begin
                    if (tx_byte_cnt < tx_frame_len) begin
                        case (tx_pkt_type)
                            TYPE_ARP: begin
                                arp_data  <= rd_data;
                                arp_valid <= 1'b1;
                                arp_sof   <= (tx_byte_cnt == {BRAM_AW{1'b0}});
                                arp_eof   <= (tx_byte_cnt == tx_frame_len - {{(BRAM_AW-1){1'b0}}, 1'b1});
                            end
                            TYPE_ICMP: begin
                                icmp_data  <= rd_data;
                                icmp_valid <= 1'b1;
                                icmp_sof   <= (tx_byte_cnt == {BRAM_AW{1'b0}});
                                icmp_eof   <= (tx_byte_cnt == tx_frame_len - {{(BRAM_AW-1){1'b0}}, 1'b1});
                            end
                            default: ;
                        endcase

                        tx_byte_cnt <= tx_byte_cnt + {{(BRAM_AW-1){1'b0}}, 1'b1};
                        rd_addr     <= rd_addr + {{(BRAM_AW-1){1'b0}}, 1'b1};

                        if (tx_byte_cnt == tx_frame_len - {{(BRAM_AW-1){1'b0}}, 1'b1}) begin
                            tx_gap_cnt <= 4'd0;
                            tx_state   <= TX_GAP;
                        end
                    end else begin
                        tx_state <= TX_IDLE;
                    end
                end

                TX_GAP: begin
                    tx_gap_cnt <= tx_gap_cnt + 4'd1;
                    if (tx_gap_cnt >= 4'd3)
                        tx_state <= TX_IDLE;
                end

                default: tx_state <= TX_IDLE;
            endcase
        end
    end

endmodule
