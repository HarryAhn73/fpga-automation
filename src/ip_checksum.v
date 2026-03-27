//============================================================================
// ip_checksum.v
// IP 헤더 체크섬 계산 모듈 (RFC 1071)
//
// 사용법:
//   1) init=1 로 누적기 초기화
//   2) valid=1 로 16비트 워드를 순차 입력 (체크섬 필드는 0으로)
//   3) valid=0 이 되면 done=1, checksum 출력 유효
//
// 캐리 폴드를 2단계로 수행하여 최대 캐리 전파를 처리한다.
//============================================================================
`timescale 1ns / 1ps

module ip_checksum (
    input         clk,
    input         rst,
    input         init,       // 초기화
    input         valid,      // 데이터 유효
    input  [15:0] data,       // 16비트 워드
    output reg    done,       // 계산 완료
    output [15:0] checksum    // 체크섬 결과
);

    // 내부 누적 레지스터 (캐리 포함 32비트)
    reg [31:0] sum;

    // 캐리 폴드 1단계
    wire [16:0] fold1 = sum[15:0] + sum[31:16];
    // 캐리 폴드 2단계 (1단계에서 발생한 캐리 처리)
    wire [15:0] fold2 = fold1[15:0] + {15'b0, fold1[16]};

    // 최종 체크섬: 1의 보수 반전
    assign checksum = ~fold2;

    // valid 이전 사이클 상태 (하강 에지 검출용)
    reg valid_d;

    always @(posedge clk) begin
        if (rst) begin
            sum     <= 32'd0;
            done    <= 1'b0;
            valid_d <= 1'b0;
        end else begin
            valid_d <= valid;

            if (init) begin
                // 누적기 초기화
                sum  <= 32'd0;
                done <= 1'b0;
            end else if (valid) begin
                // 16비트 워드 누적 (32비트로 확장하여 캐리 보존)
                sum  <= sum + {16'd0, data};
                done <= 1'b0;
            end else if (valid_d && !valid) begin
                // valid 하강 에지: 계산 완료
                done <= 1'b1;
            end
        end
    end

endmodule
