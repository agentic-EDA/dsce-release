// Use the exported frame grid, including padded edges. Data bytes are numbered independently
// of the DUT's bank layout and checked at every output handshake.
import dsce_dsce_frame_package::*;
import dsce_case_config_pkg::*;
module frame_test;
    logic clk = 0, rst_n = 0, ready = 0;
    logic [1:0] push = 0, meta = 0, done = 0;
    chunk_st a, b, result, stalled;
    chunk_metadata_st ma, mb;
    status_st sa, sb;
    logic valid, finished, chunks_ready;
    logic [7:0] error;
    localparam int SLICES = SLICE_GRID_SLICE_COUNT;
    localparam int COLS = SLICE_GRID_SLICES_PER_LINE;
    localparam int ROWS = MODEL_SLICE_HEIGHT;
`ifdef DSCE_BAND_STREAM
    localparam int BATCH = COLS;
`else
    localparam int BATCH = SLICES;
`endif
    int written[SLICES], consumed[SLICES];
    int cycle, bytes, beat;
    frame_probe probe(.*);

    task automatic tick;
        #1; clk = 1; #1; clk = 0; #1;
        cycle++;
        if (cycle > 5000 + SLICES * ROWS * (DSC_CHUNK_SIZE + 16) || error != 0) $fatal(1, "timeout or frame error");
    endtask
    task automatic accept_chunks;
        #1;
        if (!chunks_ready) tick();
        if (!chunks_ready) $fatal(1, "replay longer than one cycle");
        tick();
    endtask
    function automatic int length(input int s, y);
        if (!DSC_VBR_ENABLE) return DSC_CHUNK_SIZE;
        return (s == SLICES-1) ? DSC_CHUNK_SIZE + 2 : ((y == 0) ? 0 : DSC_CHUNK_SIZE - 8 + ((s+y) % 11));
    endfunction
    function automatic logic [7:0] sample(input int s, i);
        return 8'(s*37 + i*17 + (i >> 8));
    endfunction
    task automatic send(input int s, limit, input logic [7:0] mask, output chunk_st word);
        word = '0;
        word.slice_id = 16'(s);
        for (int i = 0; i < 8; i++) begin
            if (mask[i] && written[s] < limit) begin
                word.byte_enable[i] = 1;
                word.data[i*8 +: 8] = sample(s, written[s]);
                written[s]++;
            end
        end
        word.last = 8'(written[s] == limit);
    endtask
    task automatic check_beat(input int s, y, off, size);
        int count, idx;
        logic [7:0] expected;
        count = (size-off < 8) ? size-off : 8;
        ready = 0;
        #1;
        if (!valid) $fatal(1, "unexpected bubble");
        if (beat % 5 == 0 || (s >= 0 && s%COLS == COLS-1 && y == ROWS-1 && off+count == size)) begin
            stalled = result;
            tick();
            if (finished || !valid || stalled !== result) $fatal(1, "unstable under stall");
        end
        if (result.byte_enable != 8'((1 << count)-1)) $fatal(1, "enable");
        if (s >= 0) begin
            if (result.slice_id != s || result.y != y || result.x != s%COLS || result.band != s/COLS) $fatal(1, "order");
            for (int i = 0; i < count; i++) begin
                idx = off+i;
                if (DSC_VBR_ENABLE && idx < 2)
                    expected = 8'(length(s,y) >> (idx == 0 ? 8 : 0));
                else begin
                    expected = sample(s, consumed[s]);
                    consumed[s]++;
                end
                if (result.data[i*8 +: 8] !== expected)
                    $fatal(1, "byte mismatch slice=%0d y=%0d index=%0d", s,y,idx);
            end
        end
        if (result.last != (s == SLICES-1 && y == ROWS-1 && off+count == size)) $fatal(1, "last");
        bytes += count;
        beat++;
        ready = 1;
        tick();
    endtask
    task automatic check_reset;
        rst_n = 0;
        tick();
        if (valid || finished) $fatal(1, "valid after synchronous reset");
        rst_n = 1;
        tick();
        if (valid || finished || !chunks_ready) $fatal(1, "stale transfer on restart");
    endtask
    initial begin
        int lim[SLICES], size;
        bit dual_meta, bad_size;
        dual_meta = $test$plusargs("dual_meta");
        bad_size = $test$plusargs("bad_size");
        cycle = 0; beat = 0; bytes = 0;
        tick(); rst_n = 1;
        // Force a collision across different slices of the same parity,
        // then reset before replay. No stale pending state may survive.
        a = '0; b = '0; b.slice_id = 2;
        a.byte_enable = 8'hff; b.byte_enable = 8'hff;
`ifdef DSCE_BAND_STREAM
        // A token from the next band must wait even if its parity slot is free.
        push = 2; meta = 2; done = 2;
        mb = '0; mb.slice_id = 2;
        sb = '0; sb.slice_id = 2;
        repeat (3) begin
            tick();
            if (probe.cb.rdy || probe.m1.rdy || probe.s1.rdy || valid || finished)
                $fatal(1, "accepted future band");
        end
        meta = 0; done = 0;
`else
        push = 3; accept_chunks();
        if (chunks_ready) $fatal(1, "missing same-parity stall");
`endif
        push = 0; rst_n = 0; tick(); rst_n = 1; #1;
        if (!chunks_ready) $fatal(1, "pending replay after reset");
        for (int base = 0; base < SLICES; base += BATCH) begin
            ready = 0;
            for (int s = base; s < base+BATCH; s++) begin
                written[s] = 0; consumed[s] = 0; lim[s] = 0;
                for (int y = 0; y < ROWS; y += dual_meta ? 2 : 1) begin
                    ma = '0; ma.slice_id = 16'(s); ma.last = 8'(y == ROWS-1);
                    ma.size = 16'(length(s,y)); lim[s] += length(s,y);
                    meta = 1;
                    if (dual_meta) begin
                        mb = ma;
                        mb.size = 16'(length(s,y+1));
                        mb.last = 8'(y == ROWS-2);
                        lim[s] += length(s,y+1);
                        meta = 3;
                        // Preserve the total but corrupt two individual row sizes.
                        if (bad_size && s == 0 && y == 0) begin
                            ma.size--;
                            mb.size++;
                        end
                    end
                    tick();
                end
            end
            meta = 0;
            for (int s = base; s < base+BATCH; s += 2) begin
                // Start with two partial beats into the same slice, then
                // deliver unaligned full beats to two different slices.
                send(s,lim[s],8'h95,a); send(s,lim[s],8'had,b); push = 3; accept_chunks();
                // Nine bytes into the same slice hit one bank twice.
                if (chunks_ready) $fatal(1, "missing conflict replay");
                while (written[s] < lim[s] || (s+1 < SLICES && written[s+1] < lim[s+1])) begin
                    send(s,lim[s],8'hff,a); b = '0;
                    if (s+1 < SLICES) send(s+1,lim[s+1],8'hff,b);
                    push = {|b.byte_enable, |a.byte_enable}; accept_chunks();
                    if (!chunks_ready) $fatal(1, "unexpected cross-parity stall");
                end
                push = 0;
                sa = '0; sa.slice_id = 16'(s); sa.done = 1;
                sb = sa; sb.slice_id = 16'(s+1); done = (s+1 < SLICES) ? 3 : 1; tick(); done = 0;
            end
            tick();
            if (bad_size) begin
                ready = 1;
                repeat (16) begin
                    if (valid || finished) $fatal(1, "published invalid CBR frame");
                    tick();
                end
                $display("PASS invalid CBR rows blocked");
                break;
            end
            if (base != 0) tick();
            if ($test$plusargs("reset_output")) begin
                ready = 0;
                tick();
                if (!valid) $fatal(1, "no held output");
                check_reset();
                $display("PASS reset during stalled output");
                break;
            end
            if (base == 0) for (int i = 0; i < 132; i+=8) check_beat(-1,0,i,132);
            for (int band = base/COLS; band < (base+BATCH)/COLS; band++)
                for (int y = 0; y < ROWS; y++)
                    for (int s = band*COLS; s < (band+1)*COLS; s++) begin
                        size = length(s,y) + (DSC_VBR_ENABLE ? 2 : 0);
                        for (int i = 0; i < size; i+=8) check_beat(s,y,i,size);
                    end
            if (base+BATCH < SLICES && (finished || !chunks_ready))
                $fatal(1, "failed to recycle band after final beat");
        end
        if (!bad_size && !$test$plusargs("reset_output")) begin
            if (!finished) $fatal(1, "missing status");
            for (int s = 0; s < SLICES; s++)
                if (consumed[s] != lim[s]) $fatal(1, "length");
            check_reset();
            $display("PASS frame=%0dx%0d slices=%0d vbr=%0d bytes=%0d cycles=%0d", DSC_PIC_WIDTH, DSC_PIC_HEIGHT, SLICES, DSC_VBR_ENABLE, bytes, cycle);
        end
        $finish;
    end
endmodule
