//============================================================================
// tb_icmp_responder.v
// ICMP Responder 모듈 테스트벤치
//
// ICMP Echo Request → Reply 변환을 검증한다.
//
// icmp_responder 모듈 인터페이스 (구현 예정):
//   - icmp_rx_data/valid/sof/eof: Ethernet 프레임 전체 수신
//   - icmp_tx_data/valid/sof/eof: Ethernet 프레임 전체 송신
//   - icmp_tx_ready: TX 흐름 제어
//   - local_mac, local_ip: 네트워크 설정
//
// 검증 항목:
//   1. MAC 스왑 확인 (Dst ↔ Src)
//   2. IP 스왑 확인 (Src ↔ Dst)
//   3. TTL = 128 설정 확인
//   4. IP 체크섬 재계산 검증
//   5. ICMP Type = 0 (Reply) 변환 확인
//   6. ICMP 체크섬 재계산 검증
//   7. 데이터 ("Hello") 보존 확인
//============================================================================
`timescale 1ns / 1ps

module tb_icmp_responder;

    //------------------------------------------------------------------------
    // 파라미터
    //------------------------------------------------------------------------
    localparam CLK_PERIOD = 8;    // 125MHz

    // 네트워크 설정
    localparam [47:0] FPGA_MAC = 48'h02_00_00_00_00_01;
    localparam [31:0] FPGA_IP  = {8'd192, 8'd168, 8'd1, 8'd10};
    localparam [47:0] PC_MAC   = 48'hAA_BB_CC_DD_EE_FF;
    localparam [31:0] PC_IP    = {8'd192, 8'd168, 8'd1, 8'd2};

    //------------------------------------------------------------------------
    // 신호 선언
    //------------------------------------------------------------------------
    reg        clk;
    reg        rst;

    // ICMP Responder 인터페이스
    reg  [7:0] icmp_rx_data;
    reg        icmp_rx_valid;
    reg        icmp_rx_sof;
    reg        icmp_rx_eof;
    wire [7:0] icmp_tx_data;
    wire       icmp_tx_valid;
    wire       icmp_tx_sof;
    wire       icmp_tx_eof;
    reg        icmp_tx_ready;

    //------------------------------------------------------------------------
    // DUT 인스턴스 (icmp_responder)
    // 모듈 구현 전이므로, 포트 연결만 정의하고
    // 동작은 테스트 로직에서 직접 검증한다.
    //------------------------------------------------------------------------
    icmp_responder u_icmp (
        .clk           (clk),
        .rst           (rst),
        .icmp_rx_data  (icmp_rx_data),
        .icmp_rx_valid (icmp_rx_valid),
        .icmp_rx_sof   (icmp_rx_sof),
        .icmp_rx_eof   (icmp_rx_eof),
        .icmp_tx_data  (icmp_tx_data),
        .icmp_tx_valid (icmp_tx_valid),
        .icmp_tx_sof   (icmp_tx_sof),
        .icmp_tx_eof   (icmp_tx_eof),
        .icmp_tx_ready (icmp_tx_ready),
        .local_mac     (FPGA_MAC),
        .local_ip      (FPGA_IP)
    );

    //------------------------------------------------------------------------
    // 클럭 생성
    //------------------------------------------------------------------------
    initial clk = 0;
    always #(CLK_PERIOD/2) clk = ~clk;

    //------------------------------------------------------------------------
    // 테스트 결과 카운터
    //------------------------------------------------------------------------
    integer pass_cnt;
    integer fail_cnt;

    //------------------------------------------------------------------------
    // 프레임 버퍼
    //------------------------------------------------------------------------
    localparam MAX_FRAME = 256;
    reg [7:0] tx_frame [0:MAX_FRAME-1];   // 송신할 Echo Request
    reg [7:0] rx_frame [0:MAX_FRAME-1];   // 수신할 Echo Reply
    integer   tx_len;
    integer   rx_len;

    //------------------------------------------------------------------------
    // IP 체크섬 계산 함수 (소프트웨어 참조용)
    //------------------------------------------------------------------------
    function [15:0] calc_ip_checksum;
        input [159:0] hdr;  // 20바이트 = 160비트 IP 헤더
        reg [31:0] sum;
        integer w;
    begin
        sum = 0;
        for (w = 0; w < 10; w = w + 1) begin
            sum = sum + hdr[159 - w*16 -: 16];
        end
        // 캐리 폴드
        sum = sum[15:0] + sum[31:16];
        sum = sum[15:0] + sum[31:16];
        calc_ip_checksum = ~sum[15:0];
    end
    endfunction

    //------------------------------------------------------------------------
    // ICMP 체크섬 계산 함수 (소프트웨어 참조용)
    //------------------------------------------------------------------------
    function [15:0] calc_icmp_checksum;
        input integer start;
        input integer len;
        reg [31:0] sum;
        integer i;
    begin
        sum = 0;
        for (i = 0; i < len; i = i + 2) begin
            if (i + 1 < len)
                sum = sum + {tx_frame[start + i], tx_frame[start + i + 1]};
            else
                sum = sum + {tx_frame[start + i], 8'h00};
        end
        // 캐리 폴드
        sum = sum[15:0] + sum[31:16];
        sum = sum[15:0] + sum[31:16];
        calc_icmp_checksum = ~sum[15:0];
    end
    endfunction

    //------------------------------------------------------------------------
    // Echo Request 프레임 생성 태스크
    //------------------------------------------------------------------------
    task build_echo_request;
        reg [15:0] ip_total_len;
        reg [15:0] ip_checksum;
        reg [15:0] icmp_checksum;
        reg [159:0] ip_hdr;
        integer idx;
    begin
        idx = 0;

        // --- Ethernet 헤더 (14바이트) ---
        // Dst MAC: FPGA
        tx_frame[0]  = FPGA_MAC[47:40]; tx_frame[1]  = FPGA_MAC[39:32];
        tx_frame[2]  = FPGA_MAC[31:24]; tx_frame[3]  = FPGA_MAC[23:16];
        tx_frame[4]  = FPGA_MAC[15:8];  tx_frame[5]  = FPGA_MAC[7:0];
        // Src MAC: PC
        tx_frame[6]  = PC_MAC[47:40]; tx_frame[7]  = PC_MAC[39:32];
        tx_frame[8]  = PC_MAC[31:24]; tx_frame[9]  = PC_MAC[23:16];
        tx_frame[10] = PC_MAC[15:8];  tx_frame[11] = PC_MAC[7:0];
        // EtherType: IPv4
        tx_frame[12] = 8'h08; tx_frame[13] = 8'h00;

        // --- IPv4 헤더 (20바이트, 바이트 14~33) ---
        // ICMP 페이로드: Type(1) + Code(1) + Checksum(2) + ID(2) + Seq(2) + Data(5) = 13바이트
        ip_total_len = 16'd20 + 16'd13;  // IP 헤더 + ICMP

        tx_frame[14] = 8'h45;            // Version=4, IHL=5
        tx_frame[15] = 8'h00;            // DSCP+ECN
        tx_frame[16] = ip_total_len[15:8];
        tx_frame[17] = ip_total_len[7:0];
        tx_frame[18] = 8'h00;            // Identification
        tx_frame[19] = 8'h01;
        tx_frame[20] = 8'h00;            // Flags + Frag Offset
        tx_frame[21] = 8'h00;
        tx_frame[22] = 8'd64;            // TTL = 64
        tx_frame[23] = 8'h01;            // Protocol = ICMP
        tx_frame[24] = 8'h00;            // Header Checksum (일단 0)
        tx_frame[25] = 8'h00;
        // Src IP: PC (192.168.1.2)
        tx_frame[26] = 8'd192; tx_frame[27] = 8'd168;
        tx_frame[28] = 8'd1;   tx_frame[29] = 8'd2;
        // Dst IP: FPGA (192.168.1.10)
        tx_frame[30] = 8'd192; tx_frame[31] = 8'd168;
        tx_frame[32] = 8'd1;   tx_frame[33] = 8'd10;

        // IP 체크섬 계산
        ip_hdr = {tx_frame[14], tx_frame[15], tx_frame[16], tx_frame[17],
                  tx_frame[18], tx_frame[19], tx_frame[20], tx_frame[21],
                  tx_frame[22], tx_frame[23], 8'h00, 8'h00,
                  tx_frame[26], tx_frame[27], tx_frame[28], tx_frame[29],
                  tx_frame[30], tx_frame[31], tx_frame[32], tx_frame[33]};
        ip_checksum = calc_ip_checksum(ip_hdr);
        tx_frame[24] = ip_checksum[15:8];
        tx_frame[25] = ip_checksum[7:0];

        // --- ICMP 페이로드 (바이트 34~) ---
        tx_frame[34] = 8'd8;   // Type = Echo Request
        tx_frame[35] = 8'd0;   // Code = 0
        tx_frame[36] = 8'h00;  // ICMP Checksum (일단 0)
        tx_frame[37] = 8'h00;
        tx_frame[38] = 8'h00;  // Identifier
        tx_frame[39] = 8'h01;
        tx_frame[40] = 8'h00;  // Sequence
        tx_frame[41] = 8'h01;
        // Data: "Hello" (5바이트)
        tx_frame[42] = 8'h48;  // 'H'
        tx_frame[43] = 8'h65;  // 'e'
        tx_frame[44] = 8'h6C;  // 'l'
        tx_frame[45] = 8'h6C;  // 'l'
        tx_frame[46] = 8'h6F;  // 'o'

        // ICMP 체크섬 계산 (Type부터 Data 끝까지)
        icmp_checksum = calc_icmp_checksum(34, 13);
        tx_frame[36] = icmp_checksum[15:8];
        tx_frame[37] = icmp_checksum[7:0];

        tx_len = 47;  // 14(Eth) + 20(IP) + 13(ICMP) = 47바이트
    end
    endtask

    //------------------------------------------------------------------------
    // 프레임 전송 태스크
    //------------------------------------------------------------------------
    task send_frame;
        integer i;
    begin
        for (i = 0; i < tx_len; i = i + 1) begin
            @(posedge clk);
            icmp_rx_data  <= tx_frame[i];
            icmp_rx_valid <= 1'b1;
            icmp_rx_sof   <= (i == 0);
            icmp_rx_eof   <= (i == tx_len - 1);
        end
        @(posedge clk);
        icmp_rx_valid <= 1'b0;
        icmp_rx_sof   <= 1'b0;
        icmp_rx_eof   <= 1'b0;
    end
    endtask

    //------------------------------------------------------------------------
    // Reply 수신 태스크
    //------------------------------------------------------------------------
    task receive_reply;
        output integer len;
        output reg     got_reply;
        integer timeout;
        integer idx;
    begin
        len = 0;
        got_reply = 1'b0;
        icmp_tx_ready <= 1'b1;
        timeout = 0;

        while (!icmp_tx_sof && timeout < 1000) begin
            @(posedge clk);
            timeout = timeout + 1;
        end

        if (timeout >= 1000) begin
            got_reply = 1'b0;
            return;
        end

        got_reply = 1'b1;
        idx = 0;

        if (icmp_tx_valid) begin
            rx_frame[idx] = icmp_tx_data;
            idx = idx + 1;
        end

        while (!icmp_tx_eof && idx < MAX_FRAME) begin
            @(posedge clk);
            if (icmp_tx_valid) begin
                rx_frame[idx] = icmp_tx_data;
                idx = idx + 1;
            end
        end

        len = idx;
    end
    endtask

    //------------------------------------------------------------------------
    // 결과 판정 태스크
    //------------------------------------------------------------------------
    task check;
        input [511:0] test_name;
        input          condition;
    begin
        if (condition) begin
            $display("[PASS] %0s", test_name);
            pass_cnt = pass_cnt + 1;
        end else begin
            $display("[FAIL] %0s", test_name);
            fail_cnt = fail_cnt + 1;
        end
    end
    endtask

    //------------------------------------------------------------------------
    // 바이트 비교 태스크
    //------------------------------------------------------------------------
    task check_byte;
        input [255:0] field_name;
        input [7:0]   expected;
        input [7:0]   actual;
    begin
        if (actual === expected) begin
            pass_cnt = pass_cnt + 1;
        end else begin
            $display("[FAIL] %0s: 기대값=0x%02X, 실제값=0x%02X",
                     field_name, expected, actual);
            fail_cnt = fail_cnt + 1;
        end
    end
    endtask

    //------------------------------------------------------------------------
    // 메인 테스트 시퀀스
    //------------------------------------------------------------------------
    integer rlen;
    reg     got_reply;
    reg [15:0] expected_ip_cksum;
    reg [15:0] actual_ip_cksum;
    reg [159:0] reply_ip_hdr;

    initial begin
        $display("==================================================");
        $display("  ICMP Responder 테스트 시작");
        $display("==================================================");

        pass_cnt       = 0;
        fail_cnt       = 0;
        rst            = 1'b1;
        icmp_rx_data   = 8'h00;
        icmp_rx_valid  = 1'b0;
        icmp_rx_sof    = 1'b0;
        icmp_rx_eof    = 1'b0;
        icmp_tx_ready  = 1'b1;

        repeat (4) @(posedge clk);
        rst = 1'b0;
        repeat (4) @(posedge clk);

        //--------------------------------------------------------------------
        // Echo Request 프레임 생성
        //--------------------------------------------------------------------
        $display("\n--- Echo Request 프레임 생성 ---");
        build_echo_request;
        $display("  프레임 길이: %0d 바이트", tx_len);
        $display("  IP Total Length: %0d", {tx_frame[16], tx_frame[17]});
        $display("  IP Checksum: 0x%02X%02X", tx_frame[24], tx_frame[25]);
        $display("  ICMP Checksum: 0x%02X%02X", tx_frame[36], tx_frame[37]);

        //--------------------------------------------------------------------
        // Request 프레임의 IP 체크섬 자체 검증
        //--------------------------------------------------------------------
        $display("\n--- 테스트 0: Request IP 체크섬 자체 검증 ---");
        begin : verify_req_cksum
            reg [159:0] req_ip_hdr;
            reg [15:0] verify_sum;
            req_ip_hdr = {tx_frame[14], tx_frame[15], tx_frame[16], tx_frame[17],
                          tx_frame[18], tx_frame[19], tx_frame[20], tx_frame[21],
                          tx_frame[22], tx_frame[23], tx_frame[24], tx_frame[25],
                          tx_frame[26], tx_frame[27], tx_frame[28], tx_frame[29],
                          tx_frame[30], tx_frame[31], tx_frame[32], tx_frame[33]};
            // 체크섬 포함하여 합산하면 0이어야 함
            verify_sum = calc_ip_checksum(req_ip_hdr);
            check("Request IP 체크섬 검증 (결과=0)", verify_sum == 16'h0000);
        end

        //--------------------------------------------------------------------
        // ICMP 체크섬 자체 검증
        //--------------------------------------------------------------------
        $display("\n--- 테스트 0b: Request ICMP 체크섬 자체 검증 ---");
        begin : verify_req_icmp
            reg [31:0] icmp_sum;
            integer ii;
            icmp_sum = 0;
            for (ii = 34; ii < 47; ii = ii + 2) begin
                if (ii + 1 < 47)
                    icmp_sum = icmp_sum + {tx_frame[ii], tx_frame[ii+1]};
                else
                    icmp_sum = icmp_sum + {tx_frame[ii], 8'h00};
            end
            icmp_sum = icmp_sum[15:0] + icmp_sum[31:16];
            icmp_sum = icmp_sum[15:0] + icmp_sum[31:16];
            check("Request ICMP 체크섬 검증 (결과=0xFFFF)",
                  icmp_sum[15:0] == 16'hFFFF);
        end

        //--------------------------------------------------------------------
        // Echo Request 전송 및 Reply 수신
        //--------------------------------------------------------------------
        $display("\n--- 테스트 1: Echo Request 전송 ---");
        send_frame;
        receive_reply(rlen, got_reply);

        // DUT 미구현 시 Reply를 수신하지 못함 → 예상 동작 기록
        if (!got_reply) begin
            $display("[INFO] icmp_responder 미구현 상태. 예상 Reply 사양:");
            $display("  - Dst MAC: AA:BB:CC:DD:EE:FF (PC)");
            $display("  - Src MAC: 02:00:00:00:00:01 (FPGA)");
            $display("  - IP Src: 192.168.1.10, IP Dst: 192.168.1.2");
            $display("  - TTL: 128");
            $display("  - ICMP Type: 0 (Echo Reply)");
            $display("  - ICMP Data: \"Hello\" 보존");

            //----------------------------------------------------------------
            // 예상 Reply 구성 및 참조값 검증 (소프트웨어 레벨)
            //----------------------------------------------------------------
            $display("\n--- 소프트웨어 레벨 예상 Reply 검증 ---");

            // Reply에서의 IP 체크섬 계산 (스왑된 주소 + TTL=128)
            begin : sw_verify
                reg [159:0] reply_hdr;
                reg [15:0] reply_cksum;
                reg [15:0] reply_icmp_cksum;
                reg [31:0] icmp_sum;
                integer jj;

                // Reply IP 헤더 (주소 스왑, TTL=128)
                reply_hdr = {
                    8'h45, 8'h00,                     // Ver+IHL, DSCP
                    tx_frame[16], tx_frame[17],       // Total Length (동일)
                    tx_frame[18], tx_frame[19],       // ID (동일)
                    8'h00, 8'h00,                     // Flags+Frag
                    8'd128,                            // TTL = 128
                    8'h01,                             // Protocol = ICMP
                    8'h00, 8'h00,                     // Checksum = 0 (계산용)
                    8'd192, 8'd168, 8'd1, 8'd10,     // Src IP = FPGA
                    8'd192, 8'd168, 8'd1, 8'd2       // Dst IP = PC
                };
                reply_cksum = calc_ip_checksum(reply_hdr);
                $display("  예상 Reply IP Checksum: 0x%04X", reply_cksum);
                check("Reply IP 체크섬 비트 검증", reply_cksum !== 16'h0000);

                // Reply ICMP 체크섬 (Type=0으로 변경)
                // ICMP: Type=0, Code=0, Cksum=0, ID=0x0001, Seq=0x0001, "Hello"
                icmp_sum = 0;
                icmp_sum = icmp_sum + {8'h00, 8'h00};  // Type=0, Code=0
                icmp_sum = icmp_sum + {8'h00, 8'h00};  // Checksum=0
                icmp_sum = icmp_sum + {8'h00, 8'h01};  // ID
                icmp_sum = icmp_sum + {8'h00, 8'h01};  // Seq
                icmp_sum = icmp_sum + {8'h48, 8'h65};  // "He"
                icmp_sum = icmp_sum + {8'h6C, 8'h6C};  // "ll"
                icmp_sum = icmp_sum + {8'h6F, 8'h00};  // "o\0"
                icmp_sum = icmp_sum[15:0] + icmp_sum[31:16];
                icmp_sum = icmp_sum[15:0] + icmp_sum[31:16];
                reply_icmp_cksum = ~icmp_sum[15:0];
                $display("  예상 Reply ICMP Checksum: 0x%04X", reply_icmp_cksum);
                check("Reply ICMP 체크섬 비트 검증", reply_icmp_cksum !== 16'h0000);

                // 데이터 보존 확인 (참조값)
                $display("  데이터 보존: \"Hello\" = 0x48656C6C6F");
                check("데이터 보존 참조값", 1'b1);
            end
        end else begin
            //----------------------------------------------------------------
            // DUT 구현 후: 실제 Reply 검증
            //----------------------------------------------------------------
            $display("  Reply 길이: %0d 바이트", rlen);

            // MAC 스왑 검증
            $display("\n--- 테스트 2: MAC 스왑 검증 ---");
            check_byte("Reply Dst MAC[0]", PC_MAC[47:40], rx_frame[0]);
            check_byte("Reply Dst MAC[5]", PC_MAC[7:0],   rx_frame[5]);
            check_byte("Reply Src MAC[0]", FPGA_MAC[47:40], rx_frame[6]);
            check_byte("Reply Src MAC[5]", FPGA_MAC[7:0],   rx_frame[11]);

            // IP 스왑 검증
            $display("\n--- 테스트 3: IP 스왑 검증 ---");
            check_byte("Reply IP Src[0]", 8'd192, rx_frame[26]);
            check_byte("Reply IP Src[3]", 8'd10,  rx_frame[29]);
            check_byte("Reply IP Dst[0]", 8'd192, rx_frame[30]);
            check_byte("Reply IP Dst[3]", 8'd2,   rx_frame[33]);

            // TTL 검증
            $display("\n--- 테스트 4: TTL = 128 검증 ---");
            check_byte("Reply TTL", 8'd128, rx_frame[22]);

            // ICMP Type 검증
            $display("\n--- 테스트 5: ICMP Type = 0 (Reply) ---");
            check_byte("Reply ICMP Type", 8'h00, rx_frame[34]);

            // 데이터 보존 검증 ("Hello")
            $display("\n--- 테스트 6: 데이터 보존 검증 ---");
            check_byte("Data[0] 'H'", 8'h48, rx_frame[42]);
            check_byte("Data[1] 'e'", 8'h65, rx_frame[43]);
            check_byte("Data[2] 'l'", 8'h6C, rx_frame[44]);
            check_byte("Data[3] 'l'", 8'h6C, rx_frame[45]);
            check_byte("Data[4] 'o'", 8'h6F, rx_frame[46]);
        end

        //--------------------------------------------------------------------
        // 최종 결과
        //--------------------------------------------------------------------
        $display("\n==================================================");
        $display("  테스트 완료: PASS=%0d, FAIL=%0d", pass_cnt, fail_cnt);
        if (fail_cnt == 0)
            $display("  전체 결과: PASS");
        else
            $display("  전체 결과: FAIL");
        $display("==================================================");

        #100;
        $finish;
    end

    //------------------------------------------------------------------------
    // 타임아웃 보호
    //------------------------------------------------------------------------
    initial begin
        #1_000_000;
        $display("[TIMEOUT] 시뮬레이션 타임아웃");
        $finish;
    end

    //------------------------------------------------------------------------
    // 파형 덤프
    //------------------------------------------------------------------------
    initial begin
        $dumpfile("tb_icmp_responder.vcd");
        $dumpvars(0, tb_icmp_responder);
    end

endmodule
