package dwt_file_io_utils;
    typedef struct {
        int width;
        int height;
        int in_w;
        int work_w;
        int ll_width;
        int ll_height;
        int lh_width;
        int lh_height;
        int hl_width;
        int hl_height;
        int hh_width;
        int hh_height;
    } dwt_meta_t;

    task automatic init_meta(output dwt_meta_t meta);
        begin
            meta.width = -1;
            meta.height = -1;
            meta.in_w = -1;
            meta.work_w = -1;
            meta.ll_width = -1;
            meta.ll_height = -1;
            meta.lh_width = -1;
            meta.lh_height = -1;
            meta.hl_width = -1;
            meta.hl_height = -1;
            meta.hh_width = -1;
            meta.hh_height = -1;
        end
    endtask

    task automatic read_dwt_meta(
        input  string case_base,
        output dwt_meta_t meta,
        output bit ok
    );
        string path;
        string line;
        int fd;
        int value;
        begin
            init_meta(meta);
            ok = 1'b0;
            path = {case_base, "_meta.txt"};
            fd = $fopen(path, "r");
            if (fd == 0) begin
                $display("[FAIL] unable to open meta file: %s", path);
            end else begin
                while ($fgets(line, fd)) begin
                    if ($sscanf(line, "WIDTH=%d", value) == 1) begin
                        meta.width = value;
                    end else if ($sscanf(line, "HEIGHT=%d", value) == 1) begin
                        meta.height = value;
                    end else if ($sscanf(line, "IN_W=%d", value) == 1) begin
                        meta.in_w = value;
                    end else if ($sscanf(line, "WORK_W=%d", value) == 1) begin
                        meta.work_w = value;
                    end else if ($sscanf(line, "LL_WIDTH=%d", value) == 1) begin
                        meta.ll_width = value;
                    end else if ($sscanf(line, "LL_HEIGHT=%d", value) == 1) begin
                        meta.ll_height = value;
                    end else if ($sscanf(line, "LH_WIDTH=%d", value) == 1) begin
                        meta.lh_width = value;
                    end else if ($sscanf(line, "LH_HEIGHT=%d", value) == 1) begin
                        meta.lh_height = value;
                    end else if ($sscanf(line, "HL_WIDTH=%d", value) == 1) begin
                        meta.hl_width = value;
                    end else if ($sscanf(line, "HL_HEIGHT=%d", value) == 1) begin
                        meta.hl_height = value;
                    end else if ($sscanf(line, "HH_WIDTH=%d", value) == 1) begin
                        meta.hh_width = value;
                    end else if ($sscanf(line, "HH_HEIGHT=%d", value) == 1) begin
                        meta.hh_height = value;
                    end
                end
                $fclose(fd);

                ok = (meta.width > 0) && (meta.height > 0) &&
                     (meta.in_w > 0) && (meta.work_w > 0) &&
                     (meta.ll_width >= 0) && (meta.ll_height >= 0) &&
                     (meta.lh_width >= 0) && (meta.lh_height >= 0) &&
                     (meta.hl_width >= 0) && (meta.hl_height >= 0) &&
                     (meta.hh_width >= 0) && (meta.hh_height >= 0);
                if (!ok) begin
                    $display("[FAIL] incomplete meta file: %s", path);
                end
            end
        end
    endtask
endpackage
