%% Generate Pupil Masks, Collages, and Quantitative Evaluation Metrics
% =========================================================================
% Self-contained MATLAB script (Base MATLAB + Image Processing Toolbox).
% Click "Run" in MATLAB after pasting your folder paths below.
%
% What this script produces inside outDir:
%   1. pupil_masks\ + pupil_masks.zip        (extracted binary pupil masks)
%   2. collages\    + collages.zip           (overlay | iris | instructor)
%   3. pupil_metrics_per_image.csv           (per-frame metrics for every matched mask)
%   4. pupil_metrics_summary.csv             (macro mean/SD/median/IQR/min/max + global)
%   5. pupil_evaluation_report.xlsx          (Excel workbook with Summary & Per_Image tabs)
%   6. pupil_metrics_summary.txt             (human-readable summary report)
% =========================================================================
clear; clc;

%% ========================================================================
%  STEP 1: PASTE YOUR FOLDER PATHS HERE
%  ========================================================================
% 1) Folder containing YOUR binary iris masks (e.g., <name>_mask.png)
irisDir  = "E:\download2\iris_segmentation_project\result_ubiris\binary_masks";

% 2) Folder containing YOUR boundary overlay images (e.g., <name>.jpg or .png)
ovDir    = "E:\download2\iris_segmentation_project\result_ubiris\boundary_overlays";

% 3) Folder containing the INSTRUCTOR'S ground-truth pupil masks
%    (supports both <name>.jpg and <name>_mask.png automatically)
instDir  = "E:\download2\ubiris dataset images and masks\ubiris dataset images and masks\Frameselected mask";

% 4) Output folder where pupil masks, collages, zips, and metric files will be saved
outDir   = "E:\download2\iris_segmentation_project\result_ubiris\comparision_ubiris";
%% ========================================================================

% Create output subfolders
pupDir = fullfile(outDir, 'pupil_masks');
colDir = fullfile(outDir, 'collages');
if ~exist(outDir, 'dir'), mkdir(outDir); end
if ~exist(pupDir, 'dir'), mkdir(pupDir); end
if ~exist(colDir, 'dir'), mkdir(colDir); end

% Collect all predicted iris masks
files = dir(fullfile(irisDir, '*_mask.png'));
if isempty(files)
    error('No *_mask.png files found in irisDir:\n  %s', irisDir);
end

useText = exist('insertText', 'file') == 2; % optional (Computer Vision Toolbox)
nCollage = 0;
noHole = {};

% Accumulators for per-image evaluation metrics
imgIDs       = {};
gtFiles      = {};
hasHole      = [];
predAreas    = [];
gtAreas      = [];
diceVals     = [];
iouVals      = [];
precVals     = [];
recVals      = [];
specVals     = [];
accVals      = [];
hdVals       = [];
hd95Vals     = [];
assdVals     = [];
centErrVals  = [];
radErrVals   = [];
areaRatVals  = [];
tpVals       = [];
fpVals       = [];
fnVals       = [];
tnVals       = [];

% Global (micro-averaged / pixel-pooled) confusion counts
totalTP = 0; totalFP = 0; totalFN = 0; totalTN = 0;

fprintf('Processing %d iris masks...\n', numel(files));

for k = 1:numel(files)
    fname = files(k).name;
    base  = fname(1:end-9); % strip "_mask.png"

    % ---- 1. Iris mask -> Pupil mask (fill the central black hole) ----
    iris = imread(fullfile(irisDir, fname));
    if size(iris, 3) > 1, iris = rgb2gray(iris); end
    iris  = iris > 127;
    pupil = imfill(iris, 'holes') & ~iris;
    pupil = bwareafilt(pupil, 1); % keep largest enclosed hole (the pupil)

    holeDetected = any(pupil(:));
    if ~holeDetected
        noHole{end+1} = base; %#ok<SAGROW>
    end
    imwrite(uint8(pupil) * 255, fullfile(pupDir, [base '_pupil_mask.png']));

    % ---- 2. Find matching instructor ground-truth mask (.jpg or _mask.png) ----
    instPath = findMatchingFile(instDir, base, {'.jpg', '_mask.png', '.png', '.jpeg', '.bmp'});
    if strlength(instPath) == 0
        continue; % frame not in instructor's selected subset
    end

    inst = imread(instPath);
    if size(inst, 3) > 1, inst = rgb2gray(inst); end
    inst = inst > 127;

    % Resize safety check (in case of any dimension mismatch)
    if ~isequal(size(pupil), size(inst))
        inst = imresize(inst, size(pupil), 'nearest');
    end

    % ---- 3. Compute quantitative segmentation metrics ----
    tp = nnz( pupil &  inst);
    fp = nnz( pupil & ~inst);
    fn = nnz(~pupil &  inst);
    tn = nnz(~pupil & ~inst);

    totalTP = totalTP + tp;
    totalFP = totalFP + fp;
    totalFN = totalFN + fn;
    totalTN = totalTN + tn;

    if (2*tp + fp + fn) > 0
        dice = (2 * tp) / (2*tp + fp + fn);
    else
        dice = 1.0;
    end
    if (tp + fp + fn) > 0
        iou = tp / (tp + fp + fn);
    else
        iou = 1.0;
    end
    if (tp + fp) > 0, prec = tp / (tp + fp); else, prec = 0.0; end
    if (tp + fn) > 0, rec  = tp / (tp + fn); else, rec  = 0.0; end
    if (tn + fp) > 0, spec = tn / (tn + fp); else, spec = 0.0; end
    acc = (tp + tn) / (tp + tn + fp + fn);

    % Geometric & boundary metrics (HD, HD95, ASSD, centroid & radius error)
    predArea = tp + fp;
    gtArea   = tp + fn;
    predRad  = sqrt(predArea / pi);
    gtRad    = sqrt(gtArea / pi);
    radErr   = abs(predRad - gtRad);
    if gtArea > 0, areaRat = predArea / gtArea; else, areaRat = NaN; end

    if predArea > 0 && gtArea > 0
        [hd, hd95, assd] = computeSurfaceDistances(pupil, inst);
        sP = regionprops(pupil, 'Centroid');
        sG = regionprops(inst,  'Centroid');
        % Use area-weighted centroid if GT has multiple tiny JPEG fragments
        cP = getBinaryCentroid(pupil, sP);
        cG = getBinaryCentroid(inst,  sG);
        centErr = hypot(cP(1) - cG(1), cP(2) - cG(2));
    else
        hd = NaN; hd95 = NaN; assd = NaN; centErr = NaN;
    end

    % Store per-image row
    [~, gtName, gtExt] = fileparts(instPath);
    imgIDs{end+1, 1}      = base; %#ok<SAGROW>
    gtFiles{end+1, 1}     = [char(gtName), char(gtExt)]; %#ok<SAGROW>
    hasHole(end+1, 1)     = double(holeDetected); %#ok<SAGROW>
    predAreas(end+1, 1)   = predArea; %#ok<SAGROW>
    gtAreas(end+1, 1)     = gtArea; %#ok<SAGROW>
    diceVals(end+1, 1)    = dice; %#ok<SAGROW>
    iouVals(end+1, 1)     = iou; %#ok<SAGROW>
    precVals(end+1, 1)    = prec; %#ok<SAGROW>
    recVals(end+1, 1)     = rec; %#ok<SAGROW>
    specVals(end+1, 1)    = spec; %#ok<SAGROW>
    accVals(end+1, 1)     = acc; %#ok<SAGROW>
    hdVals(end+1, 1)      = hd; %#ok<SAGROW>
    hd95Vals(end+1, 1)    = hd95; %#ok<SAGROW>
    assdVals(end+1, 1)    = assd; %#ok<SAGROW>
    centErrVals(end+1, 1) = centErr; %#ok<SAGROW>
    radErrVals(end+1, 1)  = radErr; %#ok<SAGROW>
    areaRatVals(end+1, 1) = areaRat; %#ok<SAGROW>
    tpVals(end+1, 1)      = tp; %#ok<SAGROW>
    fpVals(end+1, 1)      = fp; %#ok<SAGROW>
    fnVals(end+1, 1)      = fn; %#ok<SAGROW>
    tnVals(end+1, 1)      = tn; %#ok<SAGROW>

    % ---- 4. Collage: overlay | our iris mask | instructor pupil mask ----
    ovPath = findMatchingFile(ovDir, base, {'.jpg', '.png', '.jpeg', '.bmp'});
    if strlength(ovPath) > 0
        ov = imread(ovPath);
        if size(ov, 3) == 1, ov = repmat(ov, [1 1 3]); end
        if ~isequal(size(ov, 1), size(iris, 1)) || ~isequal(size(ov, 2), size(iris, 2))
            ov = imresize(ov, size(iris));
        end

        irisRGB = repmat(uint8(iris) * 255, [1 1 3]);
        instRGB = repmat(uint8(inst) * 255, [1 1 3]);

        if useText
            ov      = insertText(ov,      [4 2], 'Original (boundary overlay)', 'FontSize', 12, 'BoxColor', 'black', 'TextColor', 'yellow');
            irisRGB = insertText(irisRGB, [4 2], sprintf('Our mask (Dice %.2f | IoU %.2f)', dice, iou), 'FontSize', 12, 'BoxColor', 'black', 'TextColor', 'yellow');
            instRGB = insertText(instRGB, [4 2], 'Instructor''s pupil mask', 'FontSize', 12, 'BoxColor', 'black', 'TextColor', 'yellow');
        end

        collage = [ov, irisRGB, instRGB];
        imwrite(collage, fullfile(colDir, [base '_collage.png']));
        nCollage = nCollage + 1;
    end
end

%% ========================================================================
%  STEP 2: BUILD TABLES AND EXPORT METRICS TO outDir
%  ========================================================================
nMatched = numel(imgIDs);
if nMatched == 0
    warning('No matching instructor masks were found in instDir: %s', instDir);
else
    % Per-image metrics table
    perImageTbl = table( ...
        string(imgIDs), string(gtFiles), hasHole, predAreas, gtAreas, ...
        diceVals, iouVals, precVals, recVals, specVals, accVals, ...
        hdVals, hd95Vals, assdVals, centErrVals, radErrVals, areaRatVals, ...
        tpVals, fpVals, fnVals, tnVals, ...
        'VariableNames', { ...
            'ImageID', 'GT_File', 'PupilHoleDetected', 'PredArea_px', 'GTArea_px', ...
            'Dice', 'IoU', 'Precision', 'Recall', 'Specificity', 'PixelAccuracy', ...
            'Hausdorff_px', 'HD95_px', 'ASSD_px', 'CentroidError_px', 'RadiusError_px', 'AreaRatio', ...
            'TP', 'FP', 'FN', 'TN' ...
        });

    % Global (micro-averaged) metrics
    gDice = (2 * totalTP) / max(1, 2*totalTP + totalFP + totalFN);
    gIoU  = totalTP / max(1, totalTP + totalFP + totalFN);
    gPrec = totalTP / max(1, totalTP + totalFP);
    gRec  = totalTP / max(1, totalTP + totalFN);
    gSpec = totalTN / max(1, totalTN + totalFP);
    gAcc  = (totalTP + totalTN) / max(1, totalTP + totalTN + totalFP + totalFN);

    % Summary table across all matched images
    metricNames = { ...
        'Dice Coefficient (DSC)'; ...
        'Intersection over Union (IoU)'; ...
        'Precision (PPV)'; ...
        'Recall (Sensitivity)'; ...
        'Specificity (TNR)'; ...
        'Pixel Accuracy'; ...
        'Hausdorff Distance (px)'; ...
        '95% Hausdorff Distance (px)'; ...
        'Avg. Symmetric Surface Dist. (px)'; ...
        'Centroid Localization Error (px)'; ...
        'Equivalent Radius Error (px)'; ...
        'Predicted-to-GT Area Ratio' ...
    };
    metricData = { ...
        diceVals, iouVals, precVals, recVals, specVals, accVals, ...
        hdVals, hd95Vals, assdVals, centErrVals, radErrVals, areaRatVals ...
    };
    globalVals = [gDice; gIoU; gPrec; gRec; gSpec; gAcc; NaN; NaN; NaN; NaN; NaN; NaN];

    nM = numel(metricNames);
    meanCol   = zeros(nM, 1);
    stdCol    = zeros(nM, 1);
    medCol    = zeros(nM, 1);
    q25Col    = zeros(nM, 1);
    q75Col    = zeros(nM, 1);
    minCol    = zeros(nM, 1);
    maxCol    = zeros(nM, 1);
    validNCol = zeros(nM, 1);

    for i = 1:nM
        v = metricData{i};
        v = v(~isnan(v));
        validNCol(i) = numel(v);
        if ~isempty(v)
            meanCol(i) = mean(v);
            stdCol(i)  = std(v);
            medCol(i)  = median(v);
            q25Col(i)  = localPercentile(v, 25);
            q75Col(i)  = localPercentile(v, 75);
            minCol(i)  = min(v);
            maxCol(i)  = max(v);
        else
            meanCol(i) = NaN; stdCol(i) = NaN; medCol(i) = NaN;
            q25Col(i)  = NaN; q75Col(i) = NaN; minCol(i) = NaN; maxCol(i) = NaN;
        end
    end

    summaryTbl = table( ...
        string(metricNames), validNCol, meanCol, stdCol, medCol, q25Col, q75Col, minCol, maxCol, globalVals, ...
        'VariableNames', { ...
            'Metric', 'ValidImages', 'Mean', 'StdDev', 'Median', 'Q25', 'Q75', 'Min', 'Max', 'Global_PixelPooled' ...
        });

    % Export CSV files
    perImageCsv = fullfile(outDir, 'pupil_metrics_per_image.csv');
    summaryCsv  = fullfile(outDir, 'pupil_metrics_summary.csv');
    writetable(perImageTbl, perImageCsv);
    writetable(summaryTbl,  summaryCsv);

    % Export Excel workbook with two tabs
    xlsxPath = fullfile(outDir, 'pupil_evaluation_report.xlsx');
    if isfile(xlsxPath), delete(xlsxPath); end
    writetable(summaryTbl,  xlsxPath, 'Sheet', 'Summary');
    writetable(perImageTbl, xlsxPath, 'Sheet', 'Per_Image_Metrics');

    % Export plain-text summary report
    txtPath = fullfile(outDir, 'pupil_metrics_summary.txt');
    fid = fopen(txtPath, 'w');
    fprintf(fid, '=== PUPIL SEGMENTATION EVALUATION REPORT ===\n');
    fprintf(fid, 'Total Iris Masks Processed : %d\n', numel(files));
    fprintf(fid, 'Matched Ground-Truth Masks : %d\n', nMatched);
    fprintf(fid, 'Detected Pupil Holes       : %d (%.1f%%)\n', nnz(hasHole), 100*mean(hasHole));
    fprintf(fid, 'Blank / No-Hole Masks      : %d (%.1f%%)\n', nnz(~hasHole), 100*mean(~hasHole));
    fprintf(fid, 'Collages Generated         : %d\n', nCollage);
    fprintf(fid, 'Frames with Dice >= 0.90   : %d / %d (%.1f%%)\n', nnz(diceVals >= 0.90), nMatched, 100*mean(diceVals >= 0.90));
    fprintf(fid, 'Frames with Dice >= 0.85   : %d / %d (%.1f%%)\n', nnz(diceVals >= 0.85), nMatched, 100*mean(diceVals >= 0.85));
    fprintf(fid, 'Frames with Dice <  0.50   : %d / %d (%.1f%%)\n\n', nnz(diceVals <  0.50), nMatched, 100*mean(diceVals <  0.50));
    fprintf(fid, '%-34s | %9s | %9s | %9s | %9s\n', 'Metric', 'Mean', 'StdDev', 'Median', 'Global');
    fprintf(fid, '%s\n', repmat('-', 1, 82));
    for i = 1:nM
        if isnan(globalVals(i))
            gStr = '   ---   ';
        else
            gStr = sprintf('%9.4f', globalVals(i));
        end
        fprintf(fid, '%-34s | %9.4f | %9.4f | %9.4f | %s\n', ...
            metricNames{i}, meanCol(i), stdCol(i), medCol(i), gStr);
    end
    fclose(fid);
end

%% ========================================================================
%  STEP 3: ZIP FOLDERS AND PRINT SUMMARY
%  ========================================================================
zip(fullfile(outDir, 'pupil_masks.zip'), 'pupil_masks', outDir);
if nCollage > 0
    zip(fullfile(outDir, 'collages.zip'), 'collages', outDir);
end

fprintf('\n================ EVALUATION COMPLETE ================\n');
fprintf('Pupil masks saved   : %d\n', numel(files));
fprintf('Matched GT masks    : %d\n', nMatched);
fprintf('Collages saved      : %d\n', nCollage);
fprintf('Empty pupil masks   : %d\n', numel(noHole));
if nMatched > 0
    fprintf('\n--- Key Pupil Segmentation Metrics (N = %d) ---\n', nMatched);
    fprintf('Mean Dice           : %.4f (%.2f%%) | Median: %.4f (%.2f%%)\n', mean(diceVals), 100*mean(diceVals), median(diceVals), 100*median(diceVals));
    fprintf('Mean IoU            : %.4f (%.2f%%) | Median: %.4f (%.2f%%)\n', mean(iouVals),  100*mean(iouVals),  median(iouVals),  100*median(iouVals));
    fprintf('Mean Precision      : %.4f (%.2f%%) | Median: %.4f (%.2f%%)\n', mean(precVals), 100*mean(precVals), median(precVals), 100*median(precVals));
    fprintf('Mean Recall         : %.4f (%.2f%%) | Median: %.4f (%.2f%%)\n', mean(recVals),  100*mean(recVals),  median(recVals),  100*median(recVals));
    fprintf('Mean Pixel Accuracy : %.4f (%.2f%%)\n', mean(accVals), 100*mean(accVals));
    fprintf('Global Pooled Dice  : %.4f | Global IoU: %.4f\n', gDice, gIoU);
    fprintf('Median HD95         : %.2f px | Median Centroid Error: %.2f px\n', median(hd95Vals, 'omitnan'), median(centErrVals, 'omitnan'));
    fprintf('\nExported metric files to:\n  %s\n', outDir);
end

%% ========================================================================
%  LOCAL HELPER FUNCTIONS (No extra toolboxes required)
%  ========================================================================
function matchPath = findMatchingFile(folder, baseName, suffixes)
    matchPath = "";
    for s = 1:numel(suffixes)
        candidate = fullfile(folder, [baseName, suffixes{s}]);
        if isfile(candidate)
            matchPath = string(candidate);
            return;
        end
    end
end

function [hd, hd95, assd] = computeSurfaceDistances(maskA, maskB)
    borderA = bwperim(maskA, 4);
    borderB = bwperim(maskB, 4);
    if ~any(borderA(:)) || ~any(borderB(:))
        hd = NaN; hd95 = NaN; assd = NaN;
        return;
    end
    distMapB = bwdist(borderB);
    distMapA = bwdist(borderA);
    dAB = double(distMapB(borderA));
    dBA = double(distMapA(borderB));

    hd   = max(max(dAB), max(dBA));
    hd95 = max(localPercentile(dAB, 95), localPercentile(dBA, 95));
    assd = (sum(dAB) + sum(dBA)) / (numel(dAB) + numel(dBA));
end

function c = getBinaryCentroid(bw, stats)
    if numel(stats) == 1
        c = stats.Centroid;
    else
        [r, col] = find(bw);
        c = [mean(col), mean(r)];
    end
end

function val = localPercentile(x, p)
    x = sort(x(:));
    n = numel(x);
    if n == 1
        val = x(1);
        return;
    end
    idx = 1 + (n - 1) * (p / 100);
    lo  = floor(idx);
    hi  = ceil(idx);
    val = x(lo) + (idx - lo) * (x(hi) - x(lo));
end
