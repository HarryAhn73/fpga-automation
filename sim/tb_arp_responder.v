//============================================================================
// tb_arp_responder.v
// ARP Responder 모듈 테스트벤치
//
// ARP Request → Reply 변환을 바이트 단위로 검증한다.
//
// 검증 항목:
//   1. 정상 ARP Request → Reply 변환
//   2. Reply의 Dst MAC / Src MAC / Opcode / Sender / Target 필드 검증
//   3. 잘못된 Target IP → 무응답 확인
//   4. 잘못된 Opcode → 무응답 확인
//============================================================================
`timescale 1ns / 1ps

module tb_arp_responder;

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
    reg  [7:0] arp_rx_data;
    reg        arp_rx_valid;
    reg        arp_rx_sof;
    reg        arp_rx_eof;
    wire [7:0] arp_tx_data;
    wire       arp_tx_valid;
    wire       arp_tx_sof;
    wire       arp_tx_eof;
    reg        arp_tx_ready;

    //------------------------------------------------------------------------
    // DUT 인스턴스
    //------------------------------------------------------------------------
    arp_responder u_arp (
        .clk          (clk),
        .rst          (rst),
        .arp_rx_data  (arp_rx_data),
        .arp_rx_valid (arp_rx_valid),
        .arp_rx_sof   (arp_rx_sof),
        .arp_rx_eof   (arp_rx_eof),
        .arp_tx_data  (arp_tx_data),
        .arp_tx_valid (arp_tx_valid),
        .arp_tx_sof   (arp_tx_sof),
        .arp_tx_eof   (arp_tx_eof),
        .arp_tx_ready (arp_tx_ready),
        .local_mac    (FPGA_MAC),
        .local_ip     (FPGA_IP)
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
    // ARP 프레임 버퍼 (42바이트)
    //------------------------------------------------------------------------
    reg [7:0] arp_frame [0:63];
    reg [7:0] reply_buf [0:63];
    integer   reply_len;

    //------------------------------------------------------------------------
    // ARP Request 프레임 생성 태스크
    //------------------------------------------------------------------------
    task build_arp_request;
        input [47:0] sender_mac;
        input [31:0] sender_ip;
        input [31:0] target_ip;
    begin
        // Dst MAC: 브로드캐스트
        arp_frame[0]  = 8'hFF; arp_frame[1]  = 8'hFF; arp_frame[2]  = 8'hFF;
        arp_frame[3]  = 8'hFF; arp_frame[4]  = 8'hFF; arp_frame[5]  = 8'hFF;
        // Src MAC
        arp_frame[6]  = sender_mac[47:40]; arp_frame[7]  = sender_mac[39:32];
        arp_frame[8]  = sender_mac[31:24]; arp_frame[9]  = sender_mac[23:16];
        arp_frame[10] = sender_mac[15:8];  arp_frame[11] = sender_mac[7:0];
        // EtherType: ARP (0x0806)
        arp_frame[12] = 8'h08; arp_frame[13] = 8'h06;
        // HW Type: Ethernet (0x0001)
        arp_frame[14] = 8'h00; arp_frame[15] = 8'h01;
        // Proto Type: IPv4 (0x0800)
        arp_frame[16] = 8'h08; arp_frame[17] = 8'h00;
        // HW Len: 6, Proto Len: 4
        arp_frame[18] = 8'h06; arp_frame[19] = 8'h04;
        // Opcode: Request (0x0001)
        arp_frame[20] = 8'h00; arp_frame[21] = 8'h01;
        // Sender MAC
        arp_frame[22] = sender_mac[47:40]; arp_frame[23] = sender_mac[39:32];
        arp_frame[24] = sender_mac[31:24]; arp_frame[25] = sender_mac[23:16];
        arp_frame[26] = sender_mac[15:8];  arp_frame[27] = sender_mac[7:0];
        // Sender IP
        arp_frame[28] = sender_ip[31:24]; arp_frame[29] = sender_ip[23:16];
        arp_frame[30] = sender_ip[15:8];  arp_frame[31] = sender_ip[7:0];
        // Target MAC: 00:00:00:00:00:00 (알 수 없음)
        arp_frame[32] = 8'h00; arp_frame[33] = 8'h00; arp_frame[34] = 8'h00;
        arp_frame[35] = 8'h00; arp_frame[36] = 8'h00; arp_frame[37] = 8'h00;
        // Target IP
        arp_frame[38] = target_ip[31:24]; arp_frame[39] = target_ip[23:16];
        arp_frame[40] = target_ip[15:8];  arp_frame[41] = target_ip[7:0];
    end
    endtask

    //------------------------------------------------------------------------
    // 프레임 전송 태스크 (바이트 단위)
    //------------------------------------------------------------------------
    task send_arp_frame;
        input integer len;
        integer i;
    begin
        for (i = 0; i < len; i = i + 1) begin
            @(posedge clk);
            arp_rx_data  <= arp_frame[i];
            arp_rx_valid <= 1'b1;
            arp_rx_sof   <= (i == 0);
            arp_rx_eof   <= (i == len - 1);
        end
        @(posedge clk);
        arp_rx_valid <= 1'b0;
        arp_rx_sof   <= 1'b0;
        arp_rx_eof   <= 1'b0;
    end
    endtask

    //------------------------------------------------------------------------
    // Reply 수신 태스크 (바이트 단위)
    //------------------------------------------------------------------------
    task receive_arp_reply;
        output integer len;
        output reg     got_reply;
        integer timeout;
        integer idx;
    begin
        len = 0;
        got_reply = 1'b0;
        arp_tx_ready <= 1'b1;
        timeout = 0;

        // SOF 대기 (타임아웃 500 사이클)
        while (!arp_tx_sof && timeout < 500) begin
            @(posedge clk);
            timeout = timeout + 1;
        end

        if (timeout >= 500) begin
            got_reply = 1'b0;
            return;
        end

        // SOF 감지됨 → 데이터 수집
        got_reply = 1'b1;
        idx = 0;

        // 첫 바이트 (SOF와 동시)
        if (arp_tx_valid) begin
            reply_buf[idx] = arp_tx_data;
            idx = idx + 1;
        end

        // EOF까지 수신
        while (!arp_tx_eof && idx < 64) begin
            @(posedge clk);
            if (arp_tx_valid) begin
                reply_buf[idx] = arp_tx_data;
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
        input [255:0] test_name;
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

    initial begin
        $display("==================================================");
        $display("  ARP Responder 테스트 시작");
        $display("==================================================");

        pass_cnt     = 0;
        fail_cnt     = 0;
        rst          = 1'b1;
        arp_rx_data  = 8'h00;
        arp_rx_valid = 1'b0;
        arp_rx_sof   = 1'b0;
        arp_rx_eof   = 1'b0;
        arp_tx_ready = 1'b1;

        repeat (4) @(posedge clk);
        rst = 1'b0;
        repeat (4) @(posedge clk);

        //--------------------------------------------------------------------
        // 테스트 1: 정상 ARP Request → Reply 검증
        //--------------------------------------------------------------------
        $display("\n--- 테스트 1: 정상 ARP Request → Reply ---");
        build_arp_request(PC_MAC, PC_IP, FPGA_IP);
        send_arp_frame(42);

        // Reply 수신
        receive_arp_reply(rlen, got_reply);

        check("ARP Reply 수신 여부", got_reply);

        if (got_reply) begin
            $display("  Reply 길이: %0d 바이트", rlen);

            // Dst MAC 검증 (= PC MAC)
            $display("  [검증] Dst MAC = AA:BB:CC:DD:EE:FF");
            check_byte("Dst MAC[0]", PC_MAC[47:40], reply_buf[0]);
            check_byte("Dst MAC[1]", PC_MAC[39:32], reply_buf[1]);
            check_byte("Dst MAC[2]", PC_MAC[31:24], reply_buf[2]);
            check_byte("Dst MAC[3]", PC_MAC[23:16], reply_buf[3]);
            check_byte("Dst MAC[4]", PC_MAC[15:8],  reply_buf[4]);
            check_byte("Dst MAC[5]", PC_MAC[7:0],   reply_buf[5]);

            // Src MAC 검증 (= FPGA MAC)
            $display("  [검증] Src MAC = 02:00:00:00:00:01");
            check_byte("Src MAC[0]", FPGA_MAC[47:40], reply_buf[6]);
            check_byte("Src MAC[1]", FPGA_MAC[39:32], reply_buf[7]);
            check_byte("Src MAC[2]", FPGA_MAC[31:24], reply_buf[8]);
            check_byte("Src MAC[3]", FPGA_MAC[23:16], reply_buf[9]);
            check_byte("Src MAC[4]", FPGA_MAC[15:8],  reply_buf[10]);
            check_byte("Src MAC[5]", FPGA_MAC[7:0],   reply_buf[11]);

            // EtherType 검증 (0x0806)
            $display("  [검증] EtherType = 0x0806");
            check_byte("EtherType[0]", 8'h08, reply_buf[12]);
            check_byte("EtherType[1]", 8'h06, reply_buf[13]);

            // Opcode 검증 (0x0002 = Reply)
            $display("  [검증] Opcode = 0x0002 (Reply)");
            check_byte("Opcode[0]", 8'h00, reply_buf[20]);
            check_byte("Opcode[1]", 8'h02, reply_buf[21]);

            // Sender MAC 검증 (= FPGA MAC)
            $display("  [검증] Sender MAC = 02:00:00:00:00:01");
            check_byte("Sender MAC[0]", FPGA_MAC[47:40], reply_buf[22]);
            check_byte("Sender MAC[1]", FPGA_MAC[39:32], reply_buf[23]);
            check_byte("Sender MAC[2]", FPGA_MAC[31:24], reply_buf[24]);
            check_byte("Sender MAC[3]", FPGA_MAC[23:16], reply_buf[25]);
            check_byte("Sender MAC[4]", FPGA_MAC[15:8],  reply_buf[26]);
            check_byte("Sender MAC[5]", FPGA_MAC[7:0],   reply_buf[27]);

            // Sender IP 검증 (= FPGA IP = 192.168.1.10)
            $display("  [검증] Sender IP = 192.168.1.10");
            check_byte("Sender IP[0]", 8'd192, reply_buf[28]);
            check_byte("Sender IP[1]", 8'd168, reply_buf[29]);
            check_byte("Sender IP[2]", 8'd1,   reply_buf[30]);
            check_byte("Sender IP[3]", 8'd10,  reply_buf[31]);

            // Target MAC 검증 (= PC MAC)
            $display("  [검증] Target MAC = AA:BB:CC:DD:EE:FF");
            check_byte("Target MAC[0]", PC_MAC[47:40], reply_buf[32]);
            check_byte("Target MAC[1]", PC_MAC[39:32], reply_buf[33]);
            check_byte("Target MAC[2]", PC_MAC[31:24], reply_buf[34]);
            check_byte("Target MAC[3]", PC_MAC[23:16], reply_buf[35]);
            check_byte("Target MAC[4]", PC_MAC[15:8],  reply_buf[36]);
            check_byte("Target MAC[5]", PC_MAC[7:0],   reply_buf[37]);

            // Target IP 검증 (= PC IP = 192.168.1.2)
            $display("  [검증] Target IP = 192.168.1.2");
            check_byte("Target IP[0]", 8'd192, reply_buf[38]);
            check_byte("Target IP[1]", 8'd168, reply_buf[39]);
            check_byte("Target IP[2]", 8'd1,   reply_buf[40]);
            check_byte("Target IP[3]", 8'd2,   reply_buf[41]);
        end

        //--------------------------------------------------------------------
        // 테스트 2: 잘못된 Target IP → 무응답 확인
        //--------------------------------------------------------------------
        $display("\n--- 테스트 2: 잘못된 Target IP (무응답) ---");
        repeat (10) @(posedge clk);
        build_arp_request(PC_MAC, PC_IP, {8'd192, 8'd168, 8'd1, 8'd99});
        send_arp_frame(42);
        receive_arp_reply(rlen, got_reply);
        check("잘못된 IP에 대해 무응답", !got_reply);

        //--------------------------------------------------------------------
        // 테스트 3: ARP Reply (Opcode=2) 수신 시 무응답
        //--------------------------------------------------------------------
        $display("\n--- 테스트 3: ARP Reply 수신 시 무응답 ---");
        repeat (10) @(posedge clk);
        build_arp_request(PC_MAC, PC_IP, FPGA_IP);
        // Opcode를 Reply(0x0002)로 변경
        arp_frame[20] = 8'h00;
        arp_frame[21] = 8'h02;
        send_arp_frame(42);
        receive_arp_reply(rlen, got_reply);
        check("ARP Reply에 대해 무응답", !got_reply);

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
        #500_000;
        $display("[TIMEOUT] 시뮬레이션 타임아웃");
        $finish;
    end

    //------------------------------------------------------------------------
    // 파형 덤프
    //------------------------------------------------------------------------
    initial begin
        $dumpfile("tb_arp_responder.vcd");
        $dumpvars(0, tb_arp_responder);
    end

endmodule
