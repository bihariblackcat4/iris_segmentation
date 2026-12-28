%% ========================================================================
% AUTOMATED IMAGE-DRIVEN FLEXIBLE IRIS & PUPIL SEGMENTATION (MATLAB)
% =========================================================================
% File: detect_iris_pupil_main.m
%
% Description:
%   Complete, self-contained MATLAB implementation for automated iris and
%   pupil segmentation on visible-light RGB eye images (53-image dataset
%   and generalizable to the 500-image UBIRIS dataset).
%
%   Key Capabilities:
%     1. Multi-Scale Specular Highlight & Window Reflection Inpainting
%        (inpaintReflections)
%     2. Coarse Sclera-Aware Daugman Localization + Accurate Inner Pupil
%        Boundary Detection (detectEyeBoundaries)
%     3. Flexible, Image-Driven Non-Circular Outer Iris Segmentation
%        (segmentFlexibleIris):
%        - Samples personalized iris appearance from mid-iris ciliary
%          reference sectors (upper-lateral and lower-sector matched).
%        - Detects the actual visible lateral/lower limbus transition
%          r_limbus(theta) via radial gradient & sclera-brightness penalty,
%          smoothed in the Fourier domain to allow non-circular curvature.
%        - Detects upper and lower eyelid/eyelash occlusion boundaries directly
%          from horizontally smoothed image gradients and sustained exterior
%          skin/sclera chromaticity, fitting robust parabolic eyelid arcs.
%        - Refines the visible iris region via morphological active-contour
%          smoothing (imopen + imclose + Gaussian level-set regularization)
%          and extracts the C2-smooth irregular outer iris contour (x_o, y_o).
%     4. Generates for every image:
%        - Binary iris mask (WHITE 255 = visible iris tissue only;
%          BLACK 0 = pupil and everything outside the visible iris)
%        - Boundary overlay (RED pupil contour + GREEN irregular outer
%          iris contour on the original RGB image)
%        - Final segmentation overlay (final mask boundary overlaid in RED
%          on the original RGB image)
%        - CSV summary report of successful, partially segmented, uncertain,
%          and closed-eye images.
%
% How to Run on Your Dataset in MATLAB:
%   detect_iris_pupil_main('E:\download2\Iris_Project\dataset')
% =========================================================================

function detect_iris_pupil_main(inputDir, outputBaseDir)
    % =====================================================================
    % PASTE YOUR TWO FOLDER PATHS HERE, THEN CLICK "RUN":
    % =====================================================================
    defaultInputDir  = "E:\download2\ubiris dataset images and masks\ubiris dataset images and masks\Frameselected Iamges"    ;  % <-- 1. PASTE YOUR RAW IMAGES FOLDER PATH HERE
    defaultOutputDir = "E:\download2\iris_segmentation_project\result_ubiris";     % <-- 2. PASTE YOUR EMPTY RESULTS FOLDER PATH HERE
    % =====================================================================

    if nargin < 1 || isempty(inputDir)
        inputDir = defaultInputDir;
    end
    if nargin < 2 || isempty(outputBaseDir)
        outputBaseDir = defaultOutputDir;
    end

    masksDir    = fullfile(outputBaseDir, 'binary_masks');
    boundOvDir  = fullfile(outputBaseDir, 'boundary_overlays');
    finalOvDir  = fullfile(outputBaseDir, 'final_segmentation_overlays');
    csvPath     = fullfile(outputBaseDir, 'iris_pupil_detection_summary.csv');

    if ~exist(masksDir, 'dir'),   mkdir(masksDir);   end
    if ~exist(boundOvDir, 'dir'), mkdir(boundOvDir); end
    if ~exist(finalOvDir, 'dir'), mkdir(finalOvDir); end

    % Discover RGB eye images (supports direct folder or 1-level nested subfolder)
    imgFiles = [dir(fullfile(inputDir, '*.jpg')); ...
                dir(fullfile(inputDir, '*.jpeg')); ...
                dir(fullfile(inputDir, '*.png')); ...
                dir(fullfile(inputDir, '*.bmp')); ...
                dir(fullfile(inputDir, '*.tif'))];
    if isempty(imgFiles)
        imgFiles = [dir(fullfile(inputDir, '**', '*.jpg')); ...
                    dir(fullfile(inputDir, '**', '*.jpeg')); ...
                    dir(fullfile(inputDir, '**', '*.png')); ...
                    dir(fullfile(inputDir, '**', '*.bmp')); ...
                    dir(fullfile(inputDir, '**', '*.tif'))];
        % Exclude previously generated output folders from recursive search
        if ~isempty(imgFiles)
            excludeFolders = {'overlay_images', 'binary_masks', 'boundary_overlays', ...
                              'final_segmentation_overlays', 'comparison_panels'};
            keepMask = true(numel(imgFiles), 1);
            for idxF = 1:numel(imgFiles)
                fFolder = lower(imgFiles(idxF).folder);
                for idxE = 1:numel(excludeFolders)
                    if contains(fFolder, [filesep excludeFolders{idxE}]) || ...
                       endsWith(fFolder, excludeFolders{idxE})
                        keepMask(idxF) = false;
                        break;
                    end
                end
            end
            imgFiles = imgFiles(keepMask);
        end
    end
    [~, sortIdx] = sort({imgFiles.name});
    imgFiles = imgFiles(sortIdx);

    numImages = numel(imgFiles);
    if numImages == 0
        error('No images found in directory: %s. Pass your dataset folder path, e.g.: detect_iris_pupil_main(''C:\\path\\to\\dataset'')', inputDir);
    end
    fprintf('Processing %d RGB eye images from "%s"...\n', numImages, inputDir);

    fid = fopen(csvPath, 'w');
    fprintf(fid, 'Image,Pupil detected,Iris detected,Pupil centre,Pupil radius,Iris centroid,Mean iris radius,Visible iris pixels,Visibility ratio,Status,Segmentation category\n');

    for k = 1:numImages
        fname = imgFiles(k).name;
        [~, stem, ~] = fileparts(fname);
        if isfield(imgFiles(k), 'folder') && ~isempty(imgFiles(k).folder)
            fpath = fullfile(imgFiles(k).folder, fname);
        else
            fpath = fullfile(inputDir, fname);
        end

        imgUint8 = imread(fpath);
        if size(imgUint8, 3) == 1
            imgUint8 = repmat(imgUint8, [1, 1, 3]);
        end
        imgFloat = single(imgUint8) / 255.0;

        % 1. Coarse eye localization & accurate inner pupil detection
        [irisParams, pupilParams] = detectEyeBoundaries(imgFloat);

        % 2. Flexible, image-driven non-circular outer iris segmentation & binary mask
        [maskUint8, outerXY, pupilXY, statusStr, segCategory, visRatio] = ...
            segmentFlexibleIris(imgFloat, irisParams, pupilParams);

        % 3. Save Binary Iris Mask (WHITE 255 = visible iris tissue, BLACK 0 = pupil & background)
        imwrite(maskUint8, fullfile(masksDir, [stem '_mask.png']));

        % 4. Save Boundary Overlay (RED pupil contour + GREEN irregular outer iris contour)
        boundOv = drawContourOverlay(imgUint8, outerXY, [0, 255, 0], pupilXY, [255, 0, 0]);
        imwrite(boundOv, fullfile(boundOvDir, fname));

        % 5. Save Final Segmentation Overlay (Final mask boundary in RED on original RGB image)
        finalOv = drawContourOverlay(imgUint8, outerXY, [255, 0, 0], pupilXY, [255, 0, 0]);
        imwrite(finalOv, fullfile(finalOvDir, fname));

        % 6. Write CSV summary row
        irisPx = sum(maskUint8(:) > 127);
        if ~isempty(outerXY)
            pDetStr = 'Yes'; iDetStr = 'Yes';
            xp = pupilParams(1); yp = pupilParams(2); rp = pupilParams(3);
            xc_o = mean(outerXY(:, 1)); yc_o = mean(outerXY(:, 2));
            req_o = mean(hypot(outerXY(:, 1) - xc_o, outerXY(:, 2) - yc_o));
            pCent = sprintf('"(%.1f, %.1f)"', xp, yp);
            pRad  = sprintf('%.1f', rp);
            iCent = sprintf('"(%.1f, %.1f)"', xc_o, yc_o);
            iRad  = sprintf('%.1f', req_o);
        else
            pDetStr = 'No'; iDetStr = 'No';
            pCent = 'N/A'; pRad = 'N/A'; iCent = 'N/A'; iRad = 'N/A';
        end

        fprintf(fid, '%s,%s,%s,%s,%s,%s,%s,%d,%.2f,%s,%s\n', ...
            fname, pDetStr, iDetStr, pCent, pRad, iCent, iRad, ...
            irisPx, visRatio, statusStr, segCategory);

        fprintf('[%2d/%2d] %-22s | Pixels: %5d (%.0f%%) | %s\n', ...
            k, numImages, fname, irisPx, 100 * visRatio, segCategory);
    end

    fclose(fid);
    fprintf('\nAll %d images segmented!\n  Binary masks:      %s\n  Boundary overlays: %s\n  Final overlays:    %s\n  Summary CSV:       %s\n', ...
        numImages, masksDir, boundOvDir, finalOvDir, csvPath);
end

%% ========================================================================
% HELPER 1: FLEXIBLE IMAGE-DRIVEN OUTER IRIS & BINARY MASK SEGMENTATION
% =========================================================================
function [maskUint8, outerXY, pupilXY, statusStr, segCategory, visRatio] = ...
        segmentFlexibleIris(imgRgb, irisParams, pupilParams)
    [H, W, ~] = size(imgRgb);
    xi = irisParams(1);  yi = irisParams(2);  ri = irisParams(3);  si = irisParams(4);
    xp = pupilParams(1); yp = pupilParams(2); rp = pupilParams(3); sp = pupilParams(4);

    % Check closed-eye / unreliable detection gate first
    [~, ~, ~, ~, statusStr] = classifyEyeDetection(imgRgb, irisParams, pupilParams);
    if strcmp(statusStr, 'No reliable detection')
        maskUint8   = zeros(H, W, 'uint8');
        outerXY     = [];
        pupilXY     = [];
        segCategory = 'No reliable detection (closed eye)';
        visRatio    = 0.0;
        return;
    end

    [inp, ~, ~] = inpaintReflections(imgRgb);
    R = imgaussfilt(inp(:, :, 1), 1.8, 'Padding', 'replicate');
    G = imgaussfilt(inp(:, :, 2), 1.8, 'Padding', 'replicate');
    B = imgaussfilt(inp(:, :, 3), 1.8, 'Padding', 'replicate');
    J = 0.62 * R + 0.26 * G + 0.12 * B;

    % Horizontally elongated smoothing (sigma_y=1.5, sigma_x=5.0) suppresses
    % isolated iris freckles/crypts while preserving horizontal eyelid/lash boundaries
    R_horiz    = imgaussfilt(inp(:, :, 1), [1.5, 5.0], 'Padding', 'replicate');
    G_horiz    = imgaussfilt(inp(:, :, 2), [1.5, 5.0], 'Padding', 'replicate');
    B_horiz    = imgaussfilt(inp(:, :, 3), [1.5, 5.0], 'Padding', 'replicate');
    J_horiz    = 0.62 * R_horiz + 0.26 * G_horiz + 0.12 * B_horiz;
    L_raw      = 0.299 * imgRgb(:, :, 1) + 0.587 * imgRgb(:, :, 2) + 0.114 * imgRgb(:, :, 3);
    L_raw_horiz = imgaussfilt(L_raw, [1.5, 5.0], 'Padding', 'replicate');

    [~, gy_R]    = gradient(R_horiz);
    [~, gy_J]    = gradient(J_horiz);
    [~, gy_Lraw] = gradient(L_raw_horiz);

    % 1. Sample eye-specific iris appearance from mid-iris ciliary zone
    N_th  = 72;
    deg   = single(0 : 5 : 355);
    th    = deg2rad(deg);
    cos_t = cos(th(:));
    sin_t = sin(th(:));

    ref_ang = (deg <= 45) | (deg >= 325) | ((deg >= 135) & (deg <= 215));
    r_ref_min = max(rp + 6.0, 0.42 * ri);
    r_ref_max = max(r_ref_min + 6.0, 0.72 * ri);
    r_ref_samples = linspace(r_ref_min, r_ref_max, 7);

    Xr = xi + cos_t(ref_ang) * r_ref_samples;
    Yr = yi + sin_t(ref_ang) * r_ref_samples;
    [R_ref, ~]    = fastSample2D(R, Xr, Yr, 0.0);
    [G_ref, ~]    = fastSample2D(G, Xr, Yr, 0.0);
    [J_ref, ~]    = fastSample2D(J, Xr, Yr, 0.0);
    [Lraw_ref, ~] = fastSample2D(L_raw_horiz, Xr, Yr, 0.0);

    mu_R    = median(R_ref(:));    sig_R = max(0.028, std(R_ref(:)));
    mu_G    = median(G_ref(:));    sig_G = max(0.028, std(G_ref(:)));
    mu_J    = median(J_ref(:));    sig_J = max(0.028, std(J_ref(:)));
    mu_Lraw = median(Lraw_ref(:));

    % 2. Flexible Outer Limbus Contour r_limbus(theta) around anatomical center (xc_i, yc_i)
    xc_i = 0.5 * (xi + xp);
    yc_i = max(yi, yp);
    r_search = single(floor(0.80 * ri) : 1 : floor(1.00 * ri));
    X_lim = xc_i + cos_t * r_search;
    Y_lim = yc_i + sin_t * r_search;

    [J_lim, ~] = fastSample2D(J, X_lim, Y_lim, 1.0);
    [R_lim, ~] = fastSample2D(R, X_lim, Y_lim, 1.0);
    [G_lim, ~] = fastSample2D(G, X_lim, Y_lim, 1.0);

    [dJ_lim, ~] = gradient(imgaussfilt(J_lim, [1.5, 1.5], 'Padding', 'circular'));
    [dR_lim, ~] = gradient(imgaussfilt(R_lim, [1.5, 1.5], 'Padding', 'circular'));
    [dG_lim, ~] = gradient(imgaussfilt(G_lim, [1.5, 1.5], 'Padding', 'circular'));
    grad_lim = 0.50 * dJ_lim + 0.35 * dR_lim + 0.15 * max(0.0, dG_lim);

    over_bright = max(0.0, J_lim - (mu_J + 1.8 * sig_J + 0.045));
    edge_score  = grad_lim - 0.14 * over_bright;

    r_lim_raw = zeros(N_th, 1, 'single');
    for k = 1:N_th
        ang = deg(k);
        if (ang <= 200) || (ang >= 340)
            [~, idx_pk] = max(edge_score(k, :));
            r_lim_raw(k) = max(0.80 * ri, r_search(idx_pk) - 2.0);
        else
            r_lim_raw(k) = 0.90 * ri;
        end
    end

    % Low-pass Fourier smoothing of r_lim_raw(theta)
    fft_l  = fft(r_lim_raw);
    freqs  = single([0:(N_th/2), -(N_th/2 - 1):-1]');
    fft_l  = fft_l .* exp(-0.5 * (freqs / 2.2).^2);

    % 3. Image-Driven Upper Eyelid / Eyelash Parabola y_upper(x)
    xs_col = floor(xi - 0.78 * ri) : 2 : floor(xi + 0.78 * ri);
    xs_col = xs_col(xs_col >= 0 & xs_col < W);
    numCols = numel(xs_col);
    x_u = zeros(numCols, 1, 'single');
    y_u = zeros(numCols, 1, 'single');
    w_u = zeros(numCols, 1, 'single');

    th_R_up = max(0.050, 1.35 * sig_R);
    th_J_up = max(0.050, 1.35 * sig_J);

    for idxC = 1:numCols
        x_c = xs_col(idxC);
        dx  = single(x_c - xi);
        y_lim_top = max(2, floor(yi - sqrt(max(16.0, (0.90 * ri)^2 - dx^2))));
        if abs(x_c - xp) < 0.95 * rp
            y_start = floor(yp - sqrt(max(4.0, (0.92 * rp)^2 - (x_c - xp)^2)) - 2);
        else
            y_start = floor(yp - 0.15 * rp);
        end
        y_start = min(H - 3, max(y_lim_top + 3, y_start));

        y_found = single(y_lim_top);
        edge_strength = single(0.25);
        cIdx = x_c + 1;

        for y_curr = y_start : -1 : y_lim_top
            rIdx = y_curr + 1;
            r_val = R_horiz(rIdx, cIdx);
            j_val = J_horiz(rIdx, cIdx);
            l_raw = L_raw_horiz(rIdx, cIdx);

            rTop14 = max(1, rIdx - 14);
            r_sust_up = mean(R_horiz(rTop14:rIdx, cIdx));
            j_sust_up = mean(J_horiz(rTop14:rIdx, cIdx));

            is_skin_or_sclera = ((r_val > mu_R + th_R_up) || (j_val > mu_J + th_J_up)) && ...
                                ((r_sust_up > mu_R + th_R_up + 0.015) || (j_sust_up > mu_J + th_J_up + 0.015));

            rTop22 = max(1, rIdx - 22);
            rTop6  = max(1, rIdx - 6);
            backed_by_skin = mean(R_horiz(rTop22:rTop6, cIdx)) > (mu_R + th_R_up + 0.025);
            is_dark_lash   = ((l_raw < mu_Lraw - 0.038) || (gy_Lraw(rIdx, cIdx) > 0.009)) && (y_curr < yp - 1.25 * rp);

            if is_skin_or_sclera || (is_dark_lash && backed_by_skin)
                y_found = single(y_curr + 2);
                edge_strength = 1.0 + 10.0 * abs(gy_R(rIdx, cIdx));
                break;
            end
        end
        x_u(idxC) = single(x_c - xp);
        y_u(idxC) = y_found;
        w_u(idxC) = edge_strength;
    end

    if numCols >= 7
        y_u = medfilt1(y_u, 7, 'truncate');
    end
    coeffs_u = fitConstrainedParabola(x_u, y_u, w_u, [-0.0004, 0.0030], [-0.30, 0.30]);

    % 4. Image-Driven Lower Eyelid / Lower Limbus Parabola y_lower(x)
    ref_ang_lo = (deg >= 35) & (deg <= 145);
    r_ref_lo   = linspace(max(rp + 5.0, 0.44 * ri), max(rp + 12.0, 0.68 * ri), 5);
    Xr_lo      = xc_i + cos_t(ref_ang_lo) * r_ref_lo;
    Yr_lo      = yc_i + sin_t(ref_ang_lo) * r_ref_lo;
    [R_ref_lo, ~] = fastSample2D(R, Xr_lo, Yr_lo, 0.0);
    [G_ref_lo, ~] = fastSample2D(G, Xr_lo, Yr_lo, 0.0);
    [J_ref_lo, ~] = fastSample2D(J, Xr_lo, Yr_lo, 0.0);
    mu_R_lo = max(mu_R, median(R_ref_lo(:)));
    mu_G_lo = max(mu_G, median(G_ref_lo(:)));
    mu_J_lo = max(mu_J, median(J_ref_lo(:)));

    x_l = zeros(numCols, 1, 'single');
    y_l = zeros(numCols, 1, 'single');
    w_l = zeros(numCols, 1, 'single');
    th_R_lo = max(0.060, 1.55 * sig_R);
    th_G_lo = max(0.050, 1.45 * sig_G);
    th_J_lo = max(0.060, 1.55 * sig_J);

    for idxC = 1:numCols
        x_c = xs_col(idxC);
        dx  = single(x_c - xc_i);
        local_chord = sqrt(max(16.0, (0.91 * ri)^2 - dx^2));
        y_lim_bot = min(H - 2, floor(yc_i + local_chord));
        y_start   = max(2, min(y_lim_bot - 2, floor(max(yp + rp + 4, yc_i + 0.65 * local_chord))));

        y_found = single(y_lim_bot);
        edge_strength = single(0.4);
        cIdx = x_c + 1;

        for y_curr = y_start : 1 : y_lim_bot
            rIdx   = y_curr + 1;
            rBot12 = min(H, rIdx + 12);
            r_sust = mean(R_horiz(rIdx:rBot12, cIdx));
            g_sust = mean(G_horiz(rIdx:rBot12, cIdx));
            j_sust = mean(J_horiz(rIdx:rBot12, cIdx));
            if (R_horiz(rIdx, cIdx) > mu_R_lo + th_R_lo) && (G_horiz(rIdx, cIdx) > mu_G_lo + th_G_lo) && ...
               (r_sust > mu_R_lo + th_R_lo + 0.020) && (g_sust > mu_G_lo + th_G_lo + 0.015) && (j_sust > mu_J_lo + th_J_lo + 0.020)
                y_found = single(y_curr - 1);
                edge_strength = 1.0 + 10.0 * max(0.0, gy_J(rIdx, cIdx));
                break;
            end
        end
        x_l(idxC) = dx;
        y_l(idxC) = y_found;
        w_l(idxC) = edge_strength;
    end

    if numCols >= 7
        y_l = medfilt1(y_l, 7, 'truncate');
    end
    coeffs_l = fitConstrainedParabola(x_l, y_l, w_l, [-0.0030, -0.0001], [-0.10, 0.10]);

    % 5. Construct 2D Visible Iris Region & Smooth Active Contour
    deg_360 = single(0 : 1 : 359)';
    th_360  = deg2rad(deg_360);
    r_lim_sm  = real(ifft(fft_l));
    r_lim_360 = single(interp1(double([deg(:); 360]), double([r_lim_sm(:); r_lim_sm(1)]), double(deg_360), 'spline'));

    x_lim_poly = xc_i + r_lim_360 .* cos(th_360);
    y_lim_poly = yc_i + r_lim_360 .* sin(th_360);
    mask_limbus = poly2mask(double(x_lim_poly) + 1.0, double(y_lim_poly) + 1.0, H, W);

    [xx_grid, yy_grid] = meshgrid(single(0:(W - 1)), single(0:(H - 1)));
    dx_u = xx_grid - xp;
    dx_l = xx_grid - xc_i;
    y_up_curve = coeffs_u(1) * (dx_u.^2) + coeffs_u(2) * dx_u + coeffs_u(3);
    y_lo_curve = coeffs_l(1) * (dx_l.^2) + coeffs_l(2) * dx_l + coeffs_l(3);

    y_up_at_xp = coeffs_u(3);
    if y_up_at_xp > yp - rp + 2.0
        rp_eff = min(rp, max(10.0, 0.72 * rp));
        yp_eff = max(yp, y_up_at_xp + rp_eff + 3.0);
    else
        rp_eff = rp;
        yp_eff = yp;
    end

    y_up_curve = min(y_up_curve, yp_eff - rp_eff - 3.0);
    y_lo_curve = max(y_lo_curve, yp_eff + rp_eff + 4.0);

    mask_visible_outer = mask_limbus & (yy_grid >= y_up_curve) & (yy_grid <= y_lo_curve);

    r_morph = max(3, floor(0.06 * ri));
    seDisk  = strel('disk', double(r_morph), 0);
    mask_rounded = imopen(mask_visible_outer, seDisk);
    mask_rounded = imclose(mask_rounded, seDisk);
    mask_smooth_outer = imgaussfilt(single(mask_rounded), double(max(2.0, 0.045 * ri))) > 0.45;

    [ys_m, xs_m] = find(mask_smooth_outer);
    if numel(xs_m) < 50
        maskUint8   = zeros(H, W, 'uint8');
        outerXY     = [];
        pupilXY     = [];
        statusStr   = 'No reliable detection';
        segCategory = 'No reliable detection (closed eye)';
        visRatio    = 0.0;
        return;
    end
    xc_m = single(mean(xs_m) - 1.0);
    yc_m = single(mean(ys_m) - 1.0);

    r_ray_360 = single(1.0 : 0.5 : (floor(1.25 * ri) + 5.0));
    X_r360 = min(max(round(xc_m + cos(th_360) * r_ray_360), 0), W - 1) + 1;
    Y_r360 = min(max(round(yc_m + sin(th_360) * r_ray_360), 0), H - 1) + 1;
    lin_r360 = Y_r360 + (X_r360 - 1) * H;
    in_mask_360 = mask_smooth_outer(lin_r360);

    r_mat = bsxfun(@times, single(in_mask_360), r_ray_360);
    [r_outer_360, ~] = max(r_mat, [], 2);

    x_raw_360 = xc_m + r_outer_360 .* cos(th_360);
    y_raw_360 = yc_m + r_outer_360 .* sin(th_360);
    x_outer   = smoothCircular1D(x_raw_360, 4.5);
    y_outer   = smoothCircular1D(y_raw_360, 4.5);

    x_pupil = xp + rp_eff .* cos(th_360);
    y_pupil = yp_eff + rp_eff .* sin(th_360);

    mask_outer_final = poly2mask(double(x_outer) + 1.0, double(y_outer) + 1.0, H, W);
    mask_pupil       = ((xx_grid - xp).^2 + (yy_grid - yp_eff).^2) <= (rp_eff^2);
    maskUint8        = uint8(mask_outer_final & (~mask_pupil)) * 255;

    outerXY = [x_outer(:), y_outer(:)];
    pupilXY = [x_pupil(:), y_pupil(:)];

    if strcmp(statusStr, 'Iris only')
        statusStr = 'Partially occluded';
    end

    irisPx = single(sum(maskUint8(:) > 127));
    fullAnnulus = max(1.0, pi * ((0.88 * ri)^2 - rp^2));
    visRatio = min(1.0, irisPx / fullAnnulus);

    if strcmp(statusStr, 'Uncertain detection') || (si < 1.12)
        segCategory = 'Uncertain segmentation';
    elseif (visRatio < 0.78) || strcmp(statusStr, 'Partially occluded')
        segCategory = 'Partially segmented (eyelid occluded)';
    else
        segCategory = 'Successful segmentation';
    end
end

function coeffs = fitConstrainedParabola(x, y, w, a2Bounds, a1Bounds)
    xd = double(x(:));
    yd = double(y(:));
    wd = double(w(:));
    xScale = max(1.0, max(abs(xd)));
    xn = xd / xScale;
    An = [xn.^2, xn, ones(size(xn))];
    A  = [xd.^2, xd, ones(size(xd))];
    for iter = 1:2
        W = diag(wd);
        cn = (An' * W * An + 1e-9 * eye(3)) \ (An' * W * yd);
        c  = [cn(1) / (xScale^2); cn(2) / xScale; cn(3)];
        c(1) = min(max(c(1), double(a2Bounds(1))), double(a2Bounds(2)));
        c(2) = min(max(c(2), double(a1Bounds(1))), double(a1Bounds(2)));
        pred = A * c;
        resid = abs(yd - pred);
        wd = wd .* (1.0 ./ (1.0 + (resid / 6.0).^2));
    end
    coeffs = single(c);
end

function ySm = smoothCircular1D(y, sigma)
    rad = ceil(3.5 * sigma);
    k   = (-rad : rad)';
    g   = exp(-0.5 * (k / sigma).^2);
    g   = g / sum(g);
    yPad = [y(end-rad+1:end); y(:); y(1:rad)];
    yConv = conv(yPad, g, 'valid');
    ySm = single(yConv(:));
end

function ov = drawContourOverlay(imgUint8, outerXY, colorOuter, pupilXY, colorPupil)
    ov = imgUint8;
    [H, W, ~] = size(imgUint8);
    if ~isempty(outerXY)
        ov = rasterizeClosedPolyline(ov, outerXY, colorOuter, H, W);
    end
    if ~isempty(pupilXY)
        ov = rasterizeClosedPolyline(ov, pupilXY, colorPupil, H, W);
    end
end

function img = rasterizeClosedPolyline(img, xy, rgbColor, H, W)
    pts = [xy; xy(1, :)];
    mask = false(H, W);
    for i = 1:(size(pts, 1) - 1)
        x1 = pts(i, 1); y1 = pts(i, 2);
        x2 = pts(i+1, 1); y2 = pts(i+1, 2);
        nSteps = max(2, ceil(hypot(x2 - x1, y2 - y1) * 2));
        xs = round(linspace(x1, x2, nSteps));
        ys = round(linspace(y1, y2, nSteps));
        valid = (xs >= 0) & (xs < W) & (ys >= 0) & (ys < H);
        lin = (ys(valid) + 1) + xs(valid) * H;
        mask(lin) = true;
    end
    mask = imdilate(mask, strel('disk', 1, 0));
    R = img(:, :, 1); G = img(:, :, 2); B = img(:, :, 3);
    R(mask) = rgbColor(1); G(mask) = rgbColor(2); B(mask) = rgbColor(3);
    img(:, :, 1) = R; img(:, :, 2) = G; img(:, :, 3) = B;
end

%% ========================================================================
% HELPER 2: SPECULAR HIGHLIGHT & CORNEAL WINDOW REFLECTION INPAINTING
% =========================================================================
function [inpainted, specRaw, specMask] = inpaintReflections(imgRgb)
    R = imgRgb(:, :, 1);
    G = imgRgb(:, :, 2);
    B = imgRgb(:, :, 3);
    L = 0.299 * R + 0.587 * G + 0.114 * B;

    B_bg10 = imgaussfilt(B, 10.0, 'Padding', 'replicate');
    L_bg10 = imgaussfilt(L, 10.0, 'Padding', 'replicate');
    B_bg20 = imgaussfilt(B, 20.0, 'Padding', 'replicate');
    L_bg20 = imgaussfilt(L, 20.0, 'Padding', 'replicate');
    R_bg20 = imgaussfilt(R, 20.0, 'Padding', 'replicate');

    specSmall  = ((B - B_bg10) > 0.065) & (B > 0.32) & ((L - L_bg10) > 0.045);
    specWindow = ((B - B_bg20) > 0.075) & ((L - L_bg20) > 0.055) & ...
                 (B > 0.30) & (R_bg20 < 0.60) & ((R - B) < 0.16);
    specBright = (L > 0.82) & (B > 0.72) & ((L - L_bg10) > 0.03);

    specRaw  = specSmall | specWindow | specBright;
    seDisk4  = strel('disk', 4, 0);
    specMask = imdilate(specRaw, seDisk4);
    weights  = single(~specMask);

    inpainted = imgRgb;
    sigmas = [5.0, 10.0, 18.0];
    for c = 1:3
        chan = imgRgb(:, :, c);
        for sIdx = 1:numel(sigmas)
            sig = sigmas(sIdx);
            num = imgaussfilt(chan .* weights, sig, 'Padding', 'replicate');
            den = imgaussfilt(weights, sig, 'Padding', 'replicate') + 1e-6;
            filled = num ./ den;
            chan(specMask) = filled(specMask);
        end
        inpainted(:, :, c) = chan;
    end
end

%% ========================================================================
% HELPER 3: COARSE EYE LOCALIZATION & INNER PUPIL BOUNDARY DETECTION
% =========================================================================
function [irisParams, pupilParams] = detectEyeBoundaries(imgRgb)
    [H, W, ~] = size(imgRgb);
    [inp, ~, ~] = inpaintReflections(imgRgb);
    scaleFactor = single(min(H, W)) / 320.0;

    R = inp(:, :, 1); G = inp(:, :, 2); B = inp(:, :, 3);
    R_s = imgaussfilt(R, double(2.5 * scaleFactor), 'Padding', 'replicate');
    G_s = imgaussfilt(G, double(2.5 * scaleFactor), 'Padding', 'replicate');
    B_s = imgaussfilt(B, double(2.5 * scaleFactor), 'Padding', 'replicate');

    J_limbus = 0.65 * R_s + 0.25 * G_s + 0.10 * B_s;
    [gx_L, gy_L] = gradient(J_limbus);

    stepGrid = max(2, round(4 * scaleFactor));
    xs = single(round(0.18 * W) : stepGrid : round(0.84 * W));
    ys = single(round(0.20 * H) : stepGrid : round(0.82 * H));
    [XX, YY] = meshgrid(xs, ys);
    [Ny, Nx] = size(XX);

    deg = single(0:5:355);
    thetas = deg2rad(deg);
    cos_t = reshape(cos(thetas), [numel(thetas), 1, 1]);
    sin_t = reshape(sin(thetas), [numel(thetas), 1, 1]);

    m_right = (deg <= 35) | (deg >= 325);
    m_left  = (deg >= 145) & (deg <= 215);
    m_bot   = (deg > 35) & (deg < 145);
    m_uplat = ((deg > 215) & (deg <= 245)) | ((deg >= 295) & (deg < 325));
    m_lat   = m_right | m_left;

    radii = single(round(28 * scaleFactor) : max(2, round(3 * scaleFactor)) : round(112 * scaleFactor));
    Nr = numel(radii);
    limbusScores = repmat(single(-1e9), [Nr, Ny, Nx]);

    [R_core, ~] = fastSample2D(R_s, XX, YY, 1.0);
    [G_core, ~] = fastSample2D(G_s, XX, YY, 1.0);
    [J_core, ~] = fastSample2D(J_limbus, XX, YY, 1.0);
    G_med = median(G_s(:));

    for ir = 1:Nr
        r = radii(ir);
        Xc = bsxfun(@plus, reshape(XX, [1, Ny, Nx]), r * cos_t);
        Yc = bsxfun(@plus, reshape(YY, [1, Ny, Nx]), r * sin_t);

        [gx_v, val_c] = fastSample2D(gx_L, Xc, Yc, 0.0);
        [gy_v, ~]     = fastSample2D(gy_L, Xc, Yc, 0.0);
        rad_g = min(max(bsxfun(@times, gx_v, cos_t) + bsxfun(@times, gy_v, sin_t), -0.025), 0.030);

        r_in   = 0.80 * r;
        r_out  = min(1.20 * r, r + 18.0 * scaleFactor);
        r_half = 0.55 * r;

        [Jin, ~]        = fastSample2D(J_limbus, bsxfun(@plus, reshape(XX,[1,Ny,Nx]), r_in*cos_t),   bsxfun(@plus, reshape(YY,[1,Ny,Nx]), r_in*sin_t), 0.0);
        [Jout, val_out] = fastSample2D(J_limbus, bsxfun(@plus, reshape(XX,[1,Ny,Nx]), r_out*cos_t),  bsxfun(@plus, reshape(YY,[1,Ny,Nx]), r_out*sin_t), 0.0);
        [Jhalf, ~]      = fastSample2D(J_limbus, bsxfun(@plus, reshape(XX,[1,Ny,Nx]), r_half*cos_t), bsxfun(@plus, reshape(YY,[1,Ny,Nx]), r_half*sin_t), 0.0);

        [Rin, ~]  = fastSample2D(R_s, bsxfun(@plus, reshape(XX,[1,Ny,Nx]), r_in*cos_t),  bsxfun(@plus, reshape(YY,[1,Ny,Nx]), r_in*sin_t), 0.0);
        [Rout, ~] = fastSample2D(R_s, bsxfun(@plus, reshape(XX,[1,Ny,Nx]), r_out*cos_t), bsxfun(@plus, reshape(YY,[1,Ny,Nx]), r_out*sin_t), 0.0);
        [Gin, ~]  = fastSample2D(G_s, bsxfun(@plus, reshape(XX,[1,Ny,Nx]), r_in*cos_t),  bsxfun(@plus, reshape(YY,[1,Ny,Nx]), r_in*sin_t), 0.0);
        [Gout, ~] = fastSample2D(G_s, bsxfun(@plus, reshape(XX,[1,Ny,Nx]), r_out*cos_t), bsxfun(@plus, reshape(YY,[1,Ny,Nx]), r_out*sin_t), 0.0);

        valid_circle = squeeze(mean(single(val_c), 1));
        valid_lat    = squeeze(mean(single(val_out(m_lat, :, :)), 1));

        g_right = squeeze(mean(rad_g(m_right, :, :), 1));
        g_left  = squeeze(mean(rad_g(m_left, :, :), 1));
        g_bot   = squeeze(mean(rad_g(m_bot, :, :), 1));
        g_uplat = squeeze(mean(rad_g(m_uplat, :, :), 1));

        dJ = min(max(Jout - Jin, -0.15), 0.35);
        dR = min(max(Rout - Rin, -0.15), 0.35);
        dG = min(max(Gout - Gin, -0.15), 0.35);
        step_all = 0.50 * dJ + 0.35 * dR + 0.15 * max(0.0, dG);

        s_right = squeeze(mean(step_all(m_right, :, :), 1));
        s_left  = squeeze(mean(step_all(m_left, :, :), 1));
        s_bot   = squeeze(mean(dJ(m_bot, :, :), 1));

        G_out_r = squeeze(mean(Gout(m_right, :, :), 1));
        G_out_l = squeeze(mean(Gout(m_left, :, :), 1));
        J_out_r = squeeze(mean(Jout(m_right, :, :), 1));
        J_out_l = squeeze(mean(Jout(m_left, :, :), 1));
        G_lat_out = 0.5 * (G_out_r + G_out_l);
        J_lat_out = 0.5 * (J_out_r + J_out_l);

        Jin_r = 0.5 * (squeeze(mean(Jin(m_right, :, :), 1)) + squeeze(mean(Jhalf(m_right, :, :), 1)));
        Jin_l = 0.5 * (squeeze(mean(Jin(m_left, :, :), 1))  + squeeze(mean(Jhalf(m_left, :, :), 1)));
        int_asym_pen = abs(Jin_r - Jin_l) + max(0.0, max(Jin_r, Jin_l) - min(J_out_r, J_out_l) + 0.02);

        pos_right = squeeze(mean(single(rad_g(m_right, :, :) > 0.0015), 1));
        pos_left  = squeeze(mean(single(rad_g(m_left, :, :)  > 0.0015), 1));
        pos_bot   = squeeze(mean(single(rad_g(m_bot, :, :)   > 0.0012), 1));

        core_darkness = (G_lat_out - G_core) + (J_lat_out - R_core);
        bilat_g   = min(g_right, g_left) + 0.45 * (g_right + g_left);
        bilat_s   = min(s_right, s_left) + 0.45 * (s_right + s_left);
        bilat_pos = 0.6 * min(pos_right, pos_left) + 0.4 * 0.5 * (pos_right + pos_left);
        sclera_bright = G_lat_out - (G_med - 0.04);

        score = 20.0 * bilat_g + 5.5 * max(0.0, g_bot) + 3.0 * max(0.0, g_uplat) + ...
                2.2 * bilat_s + 0.5 * max(0.0, s_bot) + 0.40 * bilat_pos + 0.15 * pos_bot + ...
                0.35 * core_darkness + 0.80 * min(max(sclera_bright, -0.25), 0.15) - 2.2 * int_asym_pen;

        valid_mask = (valid_circle > 0.84) & (valid_lat > 0.92) & ...
                     (s_right > 0.008) & (s_left > 0.008) & ...
                     (g_right > 0.0004) & (g_left > 0.0004) & ...
                     (J_core < J_lat_out - 0.03);
        score(~valid_mask) = -1e9;
        limbusScores(ir, :, :) = score;
    end

    coupledScores = limbusScores;
    seDisk8 = strel('disk', 8, 0);
    for ir = 1:Nr
        r = radii(ir);
        if r >= 62 * scaleFactor
            innerMask = (radii >= 0.18 * r) & (radii <= 0.50 * r);
            if any(innerMask)
                sliceIr = squeeze(limbusScores(ir, :, :)) > 1.05;
                outerValid = imdilate(sliceIr, seDisk8);
                innerIdx = find(innerMask);
                for kIdx = 1:numel(innerIdx)
                    ir_p = innerIdx(kIdx);
                    tmpSlice = squeeze(coupledScores(ir_p, :, :));
                    tmpSlice(outerValid) = -1e9;
                    coupledScores(ir_p, :, :) = tmpSlice;
                end
            end
        end
    end

    [s0, bestLinearIdx] = max(coupledScores(:));
    [ir_b, iy_b, ix_b] = ind2sub(size(coupledScores), bestLinearIdx);
    x0 = single(XX(iy_b, ix_b));
    y0 = single(YY(iy_b, ix_b));
    r0 = single(radii(ir_b));

    R_p = imgaussfilt(R, double(1.8 * scaleFactor), 'Padding', 'replicate');
    G_p = imgaussfilt(G, double(1.8 * scaleFactor), 'Padding', 'replicate');
    B_p = imgaussfilt(B, double(1.8 * scaleFactor), 'Padding', 'replicate');
    J_pup = 0.52 * R_p + 0.33 * G_p + 0.15 * B_p;
    [gx_P, gy_P]   = gradient(J_pup);
    [gx_Rp, gy_Rp] = gradient(R_p);

    deg_f = single(0:3:357);
    th_f  = deg2rad(deg_f);
    cos_f = reshape(cos(th_f), [numel(th_f), 1, 1]);
    sin_f = reshape(sin(th_f), [numel(th_f), 1, 1]);

    max_off_x    = max(8, floor(0.20 * r0));
    max_off_y_up = max(8, floor(0.18 * r0));
    max_off_y_dn = max(8, floor(0.12 * r0));
    pxs = single(floor(x0 - max_off_x) : 2 : floor(x0 + max_off_x));
    pys = single(floor(y0 - max_off_y_up) : 2 : floor(y0 + max_off_y_dn));
    [XX_p, YY_p] = meshgrid(pxs, pys);
    [Nyp, Nxp] = size(XX_p);
    dist_center = sqrt((XX_p - x0).^2 + (YY_p - y0).^2);

    rp_min = max(8, floor(0.17 * r0));
    rp_max = max(rp_min + 4, floor(0.38 * r0));
    radii_p = single(rp_min : 1 : rp_max);
    Nrp = numel(radii_p);

    m_pup_arc = (deg_f <= 235) | (deg_f >= 305);
    cos_p = cos_f(m_pup_arc, 1, 1);
    sin_p = sin_f(m_pup_arc, 1, 1);

    pupScores = repmat(single(-1e9), [Nrp, Nyp, Nxp]);
    pupGrad   = zeros([Nrp, Nyp, Nxp], 'single');

    for ir = 1:Nrp
        rp = radii_p(ir);
        Xc = bsxfun(@plus, reshape(XX_p, [1, Nyp, Nxp]), rp * cos_p);
        Yc = bsxfun(@plus, reshape(YY_p, [1, Nyp, Nxp]), rp * sin_p);
        [gxv, ~]  = fastSample2D(gx_P, Xc, Yc, 0.0);
        [gyv, ~]  = fastSample2D(gy_P, Xc, Yc, 0.0);
        [gxrv, ~] = fastSample2D(gx_Rp, Xc, Yc, 0.0);
        [gyrv, ~] = fastSample2D(gy_Rp, Xc, Yc, 0.0);

        rg_J = min(max(bsxfun(@times, gxv, cos_p) + bsxfun(@times, gyv, sin_p), -0.02), 0.035);
        rg_R = min(max(bsxfun(@times, gxrv, cos_p) + bsxfun(@times, gyrv, sin_p), -0.02), 0.035);
        rg   = 0.55 * rg_R + 0.45 * rg_J;

        r_pin  = 0.65 * rp;
        r_pout = min(1.30 * rp, rp + 8.0 * scaleFactor);
        [J_pin, ~]  = fastSample2D(J_pup, bsxfun(@plus, reshape(XX_p,[1,Nyp,Nxp]), r_pin*cos_p),  bsxfun(@plus, reshape(YY_p,[1,Nyp,Nxp]), r_pin*sin_p), 1.0);
        [J_pout, ~] = fastSample2D(J_pup, bsxfun(@plus, reshape(XX_p,[1,Nyp,Nxp]), r_pout*cos_p), bsxfun(@plus, reshape(YY_p,[1,Nyp,Nxp]), r_pout*sin_p), 0.0);
        [R_pin, ~]  = fastSample2D(R_p,   bsxfun(@plus, reshape(XX_p,[1,Nyp,Nxp]), r_pin*cos_p),  bsxfun(@plus, reshape(YY_p,[1,Nyp,Nxp]), r_pin*sin_p), 1.0);
        [R_pout, ~] = fastSample2D(R_p,   bsxfun(@plus, reshape(XX_p,[1,Nyp,Nxp]), r_pout*cos_p), bsxfun(@plus, reshape(YY_p,[1,Nyp,Nxp]), r_pout*sin_p), 0.0);
        [J_pcenter, ~] = fastSample2D(J_pup, XX_p, YY_p, 1.0);
        [R_pcenter, ~] = fastSample2D(R_p,   XX_p, YY_p, 1.0);

        d_ring   = 0.55 * min(max(R_pout - R_pin, -0.1), 0.25) + 0.45 * min(max(J_pout - J_pin, -0.1), 0.25);
        mean_rg  = squeeze(mean(rg, 1));
        mean_dr  = squeeze(mean(d_ring, 1));
        pos_frac = squeeze(mean(single(rg > 0.0010), 1));

        int_dark = 0.5 * (R_pcenter + squeeze(mean(R_pin, 1))) + 0.5 * (J_pcenter + squeeze(mean(J_pin, 1)));
        ecc_pen  = (dist_center / r0).^2;

        pupGrad(ir, :, :) = mean_rg;
        sc_p = 28.0 * mean_rg + 4.5 * mean_dr + 0.55 * pos_frac - 1.4 * int_dark - 0.8 * ecc_pen;
        valid_p = (mean_dr > 0.006) & (mean_rg > 0.0003);
        sc_p(~valid_p) = -1e9;
        pupScores(ir, :, :) = sc_p;
    end

    for ir = 2:(Nrp - 1)
        is_pk = (pupGrad(ir, :, :) >= pupGrad(ir - 1, :, :)) & (pupGrad(ir, :, :) >= pupGrad(ir + 1, :, :));
        pupScores(ir, :, :) = pupScores(ir, :, :) + 0.15 * single(is_pk);
    end

    [sp, bestPupIdx] = max(pupScores(:));
    [irp_b, iyp_b, ixp_b] = ind2sub(size(pupScores), bestPupIdx);
    xp = single(XX_p(iyp_b, ixp_b));
    yp = single(YY_p(iyp_b, ixp_b));
    rp = single(radii_p(irp_b));

    r_out0 = min(1.20 * r0, r0 + 18.0 * scaleFactor);
    [G_l0_vec, ~] = fastSample2D(G_s, x0 + r_out0 * cos_t(m_left),  y0 + r_out0 * sin_t(m_left), 0.0);
    [G_r0_vec, ~] = fastSample2D(G_s, x0 + r_out0 * cos_t(m_right), y0 + r_out0 * sin_t(m_right), 0.0);
    if (r0 >= 85 * scaleFactor) && (rp >= 30 * scaleFactor) && (abs(mean(G_l0_vec) - mean(G_r0_vec)) > 0.25)
        [XX_iz, YY_iz] = meshgrid(xp + (-12:1:16), yp + (-6:1:12));
        [Nyiz, Nxiz] = size(XX_iz);
        radii_iz = single(28:1:41);
        mr_z = (deg_f <= 35) | (deg_f >= 325);
        ml_z = (deg_f >= 145) & (deg_f <= 215);
        mb_z = (deg_f > 35) & (deg_f < 145);
        best_iz = single(-1e9);
        for riz = radii_iz
            Xc_z = bsxfun(@plus, reshape(XX_iz,[1,Nyiz,Nxiz]), riz * cos_f);
            Yc_z = bsxfun(@plus, reshape(YY_iz,[1,Nyiz,Nxiz]), riz * sin_f);
            [gxv_z, ~] = fastSample2D(gx_L, Xc_z, Yc_z, 0.0);
            [gyv_z, ~] = fastSample2D(gy_L, Xc_z, Yc_z, 0.0);
            rg_z = min(max(bsxfun(@times, gxv_z, cos_f) + bsxfun(@times, gyv_z, sin_f), -0.025), 0.035);
            [Jin_z, ~]  = fastSample2D(J_limbus, bsxfun(@plus, reshape(XX_iz,[1,Nyiz,Nxiz]), 0.78*riz*cos_f), bsxfun(@plus, reshape(YY_iz,[1,Nyiz,Nxiz]), 0.78*riz*sin_f), 1.0);
            [Jout_z, ~] = fastSample2D(J_limbus, bsxfun(@plus, reshape(XX_iz,[1,Nyiz,Nxiz]), 1.22*riz*cos_f), bsxfun(@plus, reshape(YY_iz,[1,Nyiz,Nxiz]), 1.22*riz*sin_f), 0.0);
            dJ_z = min(max(Jout_z - Jin_z, -0.15), 0.30);
            gr_z = squeeze(mean(rg_z(mr_z, :, :), 1));
            gl_z = squeeze(mean(rg_z(ml_z, :, :), 1));
            gb_z = squeeze(mean(rg_z(mb_z, :, :), 1));
            sr_z = squeeze(mean(dJ_z(mr_z, :, :), 1));
            sl_z = squeeze(mean(dJ_z(ml_z, :, :), 1));
            bg_z = min(gr_z, gl_z) + 0.5 * (gr_z + gl_z);
            bs_z = min(sr_z, sl_z) + 0.5 * (sr_z + sl_z);
            [Jc_z, ~] = fastSample2D(J_limbus, XX_iz, YY_iz, 1.0);
            sc_iz = 30.0 * bg_z + 6.0 * max(0.0, gb_z) + 4.0 * bs_z - 1.5 * Jc_z;
            [maxVal, idx_iz] = max(sc_iz(:));
            if maxVal > best_iz
                best_iz = maxVal;
                [iy_iz, ix_iz] = ind2sub(size(sc_iz), idx_iz);
                xi = single(XX_iz(iy_iz, ix_iz));
                yi = single(YY_iz(iy_iz, ix_iz));
                ri = single(riz);
            end
        end

        [XX_pz, YY_pz] = meshgrid(floor(xi - 5):1:floor(xi + 5), floor(yi - 5):1:floor(yi + 5));
        [Nypz, Nxpz] = size(XX_pz);
        radii_pz = single(max(8, floor(0.25 * ri)) : 1 : max(11, floor(0.38 * ri)));
        best_zp = single(-1e9);
        for rpz = radii_pz
            Xcz = bsxfun(@plus, reshape(XX_pz,[1,Nypz,Nxpz]), rpz * cos_p);
            Ycz = bsxfun(@plus, reshape(YY_pz,[1,Nypz,Nxpz]), rpz * sin_p);
            [gxvz, ~] = fastSample2D(gx_P, Xcz, Ycz, 0.0);
            [gyvz, ~] = fastSample2D(gy_P, Xcz, Ycz, 0.0);
            rgz = squeeze(mean(min(max(bsxfun(@times, gxvz, cos_p) + bsxfun(@times, gyvz, sin_p), -0.02), 0.035), 1));
            [Jpinz, ~]  = fastSample2D(J_pup, bsxfun(@plus, reshape(XX_pz,[1,Nypz,Nxpz]), 0.60*rpz*cos_p), bsxfun(@plus, reshape(YY_pz,[1,Nypz,Nxpz]), 0.60*rpz*sin_p), 1.0);
            [Jpoutz, ~] = fastSample2D(J_pup, bsxfun(@plus, reshape(XX_pz,[1,Nypz,Nxpz]), 1.35*rpz*cos_p), bsxfun(@plus, reshape(YY_pz,[1,Nypz,Nxpz]), 1.35*rpz*sin_p), 0.0);
            drz = squeeze(mean(min(max(Jpoutz - Jpinz, -0.1), 0.25), 1));
            [Jpcz, ~] = fastSample2D(J_pup, XX_pz, YY_pz, 1.0);
            scz = 28.0 * rgz + 5.5 * drz - 1.8 * Jpcz - 1.2 * ((XX_pz - xi).^2 + (YY_pz - yi).^2) / (ri^2);
            [maxZp, idx_z] = max(scz(:));
            if maxZp > best_zp
                best_zp = maxZp;
                [iyz, ixz] = ind2sub(size(scz), idx_z);
                xp = single(XX_pz(iyz, ixz));
                yp = single(YY_pz(iyz, ixz));
                rp = single(rpz);
                sp = best_zp;
            end
        end
        irisParams  = [xi, yi, ri, s0];
        pupilParams = [xp, yp, rp, sp];
        return;
    end

    [XX_f, YY_f] = meshgrid(xp + (-10:2:10), yp + (-6:2:8));
    [Nyf, Nxf] = size(XX_f);
    r_min_f = max(floor(2.1 * rp), max(26, floor(0.76 * r0)));
    r_max_f = min(round(108 * scaleFactor), floor(1.02 * r0));
    if r_max_f <= r_min_f, r_max_f = r_min_f + 6; end
    radii_f = single(r_min_f : 1 : r_max_f);
    Nrf = numel(radii_f);

    mr_f = (deg_f <= 35) | (deg_f >= 325);
    ml_f = (deg_f >= 145) & (deg_f <= 215);
    mb_f = ((deg_f > 35) & (deg_f <= 70)) | ((deg_f >= 110) & (deg_f < 145));
    mu_f = ((deg_f > 215) & (deg_f <= 245)) | ((deg_f >= 295) & (deg_f < 325));

    fineGrad  = zeros([Nrf, Nyf, Nxf], 'single');
    fineScore = repmat(single(-1e9), [Nrf, Nyf, Nxf]);

    for ir = 1:Nrf
        r = radii_f(ir);
        Xc = bsxfun(@plus, reshape(XX_f, [1, Nyf, Nxf]), r * cos_f);
        Yc = bsxfun(@plus, reshape(YY_f, [1, Nyf, Nxf]), r * sin_f);
        [gxv, vc] = fastSample2D(gx_L, Xc, Yc, 0.0);
        [gyv, ~]  = fastSample2D(gy_L, Xc, Yc, 0.0);
        rg = min(max(bsxfun(@times, gxv, cos_f) + bsxfun(@times, gyv, sin_f), -0.025), 0.035);

        r_in   = max(r - 5.0 * scaleFactor, 0.82 * r);
        r_deep = max(r - 14.0 * scaleFactor, 0.68 * r);
        r_out  = r + 5.0 * scaleFactor;

        [Jin, ~]   = fastSample2D(J_limbus, bsxfun(@plus, reshape(XX_f,[1,Nyf,Nxf]), r_in*cos_f),   bsxfun(@plus, reshape(YY_f,[1,Nyf,Nxf]), r_in*sin_f), 0.0);
        [Jdeep, ~] = fastSample2D(J_limbus, bsxfun(@plus, reshape(XX_f,[1,Nyf,Nxf]), r_deep*cos_f), bsxfun(@plus, reshape(YY_f,[1,Nyf,Nxf]), r_deep*sin_f), 0.0);
        [Jout, ~]  = fastSample2D(J_limbus, bsxfun(@plus, reshape(XX_f,[1,Nyf,Nxf]), r_out*cos_f),  bsxfun(@plus, reshape(YY_f,[1,Nyf,Nxf]), r_out*sin_f), 0.0);

        d_across = min(max(Jout - Jin, -0.15), 0.30);
        d_inside = max(0.0, Jin - Jdeep - 0.020);
        net_d    = d_across - 1.10 * d_inside;

        gr = squeeze(mean(rg(mr_f, :, :), 1));
        gl = squeeze(mean(rg(ml_f, :, :), 1));
        gb = squeeze(mean(rg(mb_f, :, :), 1));
        gu = squeeze(mean(rg(mu_f, :, :), 1));

        sr = squeeze(mean(net_d(mr_f, :, :), 1));
        sl = squeeze(mean(net_d(ml_f, :, :), 1));
        sb = squeeze(mean(net_d(mb_f, :, :), 1));

        bg = min(gr, gl) + 0.45 * (gr + gl);
        bs = min(sr, sl) + 0.45 * (sr + sl);
        fineGrad(ir, :, :) = bg + 0.25 * max(0.0, gb);

        conc_pen = ((XX_f - xp).^2 + 1.5 * (YY_f - yp).^2) / (r0^2);
        sc = 32.0 * bg + 6.5 * max(0.0, gb) + 4.0 * max(0.0, gu) + 3.8 * bs + 0.8 * max(0.0, sb) - 0.6 * conc_pen;
        val_m = (squeeze(mean(single(vc), 1)) > 0.80) & (gr > 0.0002) & (gl > 0.0002);
        sc(~val_m) = -1e9;
        fineScore(ir, :, :) = sc;
    end

    for ir = 2:(Nrf - 1)
        is_pk = (fineGrad(ir, :, :) >= fineGrad(ir - 1, :, :)) & (fineGrad(ir, :, :) >= fineGrad(ir + 1, :, :));
        fineScore(ir, :, :) = fineScore(ir, :, :) + 0.22 * single(is_pk);
    end

    [~, bestFineIdx] = max(fineScore(:));
    [ir_f, iy_f, ix_f] = ind2sub(size(fineScore), bestFineIdx);
    xi = single(XX_f(iy_f, ix_f));
    yi = single(YY_f(iy_f, ix_f));
    ri = single(radii_f(ir_f));

    irisParams  = [xi, yi, ri, s0];
    pupilParams = [xp, yp, rp, sp];
end

%% ========================================================================
% HELPER 4: ANATOMICAL VALIDATION & STATUS CLASSIFICATION
% =========================================================================
function [pDet, iDet, pCircle, iCircle, statusStr] = classifyEyeDetection(imgRgb, irisParams, pupilParams)
    [H, ~, ~] = size(imgRgb);
    xi = irisParams(1);  yi = irisParams(2);  ri = irisParams(3);  si = irisParams(4);
    xp = pupilParams(1); yp = pupilParams(2); rp = pupilParams(3); sp = pupilParams(4);

    [inp, ~, ~] = inpaintReflections(imgRgb);
    R_s = imgaussfilt(inp(:, :, 1), 2.0, 'Padding', 'replicate');
    G_s = imgaussfilt(inp(:, :, 2), 2.0, 'Padding', 'replicate');
    B_s = imgaussfilt(inp(:, :, 3), 2.0, 'Padding', 'replicate');

    deg = single(0:5:355);
    th  = deg2rad(deg);
    cos_t = cos(th);
    sin_t = sin(th);
    m_lat = (deg <= 35) | (deg >= 325) | ((deg >= 145) & (deg <= 215));
    m_top = (deg >= 225) & (deg <= 315);

    r_out = min(1.18 * ri, ri + 16.0);
    [Gout_v, ~] = fastSample2D(G_s, xi + r_out * cos_t(m_lat), yi + r_out * sin_t(m_lat), 0.0);
    [Bout_v, ~] = fastSample2D(B_s, xi + r_out * cos_t(m_lat), yi + r_out * sin_t(m_lat), 0.0);
    [Rin_v, ~]  = fastSample2D(R_s, xi + 0.78 * ri * cos_t(m_lat), yi + 0.78 * ri * sin_t(m_lat), 0.0);
    [Rtop_v, ~] = fastSample2D(R_s, xi + 0.72 * ri * cos_t(m_top), yi + 0.72 * ri * sin_t(m_top), 0.0);

    scleraChroma = mean(Bout_v) - mean(Gout_v);
    topSkinDiff  = mean(Rtop_v) - mean(Rin_v);

    if (scleraChroma < 0.0 && (yi > 0.62 * H || si < 1.35)) || (si < 0.85)
        pDet = false; iDet = false;
        pCircle = [NaN, NaN, NaN]; iCircle = [NaN, NaN, NaN];
        statusStr = 'No reliable detection';
        return;
    end

    if (topSkinDiff > 0.16) || (topSkinDiff > 0.08 && sp < 0.60)
        pDet = true; iDet = true;
        pCircle = [xp, yp, rp]; iCircle = [xi, yi, ri];
        statusStr = 'Partially occluded';
        return;
    end

    if (si < 1.12) || (sp < 0.35 && ri > 50)
        pDet = true; iDet = true;
        pCircle = [xp, yp, rp]; iCircle = [xi, yi, ri];
        statusStr = 'Uncertain detection';
        return;
    end

    pDet = true; iDet = true;
    pCircle = [xp, yp, rp]; iCircle = [xi, yi, ri];
    statusStr = 'Both boundaries detected';
end

%% ========================================================================
% HELPER 5: FAST 2D NEAREST-NEIGHBOR SAMPLE (0-INDEXED PIXEL COORDINATES)
% =========================================================================
function [out, valid] = fastSample2D(img, x, y, fillVal)
    [H, W] = size(img);
    xi = round(x);
    yi = round(y);
    valid = (xi >= 0) & (xi < W) & (yi >= 0) & (yi < H);
    xi_c = min(max(xi, 0), W - 1) + 1;
    yi_c = min(max(yi, 0), H - 1) + 1;
    linIdx = yi_c + (xi_c - 1) * H;
    out = single(img(linIdx));
    out(~valid) = single(fillVal);
end