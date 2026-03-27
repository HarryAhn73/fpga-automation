//============================================================================
// reset_sync.v
// 비동기 리셋 → 동기 리셋 변환 모듈
// 2단 FF 체인으로 메타스태빌리티 방지
//============================================================================

`timescale 1ns / 1ps

module reset_sync (
    input  wire clk,            // 동기화 대상 클럭
    input  wire async_rst_n,    // 비동기 리셋 (Active Low)
    input  wire mmcm_locked,    // MMCM 잠금 상태
    output wire sync_rst        // 동기 리셋 (Active High)
);

    // 2단 플립플롭 체인
    (* ASYNC_REG = "TRUE" *) reg [1:0] rst_chain;

    // 비동기 리셋 조건: 외부 리셋 OR MMCM 미잠금
    wire combined_rst_n;
    assign combined_rst_n = async_rst_n & mmcm_locked;

    //------------------------------------------------------------------------
    // 비동기 어서트, 동기 디어서트 패턴
    // combined_rst_n이 0이면 즉시 리셋 (비동기)
    // combined_rst_n이 1이면 클럭 에지에서 해제 (동기)
    //------------------------------------------------------------------------
    always @(posedge clk or negedge combined_rst_n) begin
        if (!combined_rst_n) begin
            rst_chain <= 2'b11;             // 리셋 어서트 (Active High)
        end else begin
            rst_chain <= {rst_chain[0], 1'b0};  // 순차적으로 디어서트
        end
    end

    // 동기 리셋 출력 (Active High)
    assign sync_rst = rst_chain[1];

endmodule
