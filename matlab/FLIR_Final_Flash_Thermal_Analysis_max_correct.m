clc; clear; close all;

%% ============================================================
% FINAL FLIR FLASH THERMAL ANALYSIS - CONFIGURATION 1
% Flash setting: Yellow = 8, Green = 1/1
% Temperature range: 20–50 °C
% Waiting time: 5 min between repetitions
% ============================================================

%% ---------------- OUTPUT FOLDER ----------------
outDir = 'results_config_1';

if ~exist(outDir,'dir')
    mkdir(outDir);
end

%% ---------------- USER SETTINGS ----------------
L = 1.1e-3;                 % effective thickness [m]
smoothWindow = 7;           % smoothing window
baselineFraction = 0.10;    % first 10% used as baseline
normalizeMode = 'peak';     % peak normalization for comparison

%% ---------------- VIDEO GROUPS CONFIGURATION 1 ----------------
groups(1).name = 'Glass';
groups(1).files = {'FLIR0626.mp4','FLIR0627.mp4','FLIR0628.mp4'};

groups(2).name = 'ITO';
groups(2).files = {'FLIR0629.mp4','FLIR0630.mp4','FLIR0631.mp4'};

groups(3).name = 'PVK_semitransparent';
groups(3).files = {'FLIR0632.mp4','FLIR0633.mp4','FLIR0634.mp4'};

groups(4).name = 'PVK_opaque';
groups(4).files = {'FLIR0635.mp4','FLIR0636.mp4','FLIR0637.mp4'};

% If you later decide FLIR0638 is valid, use this instead:
% groups(4).files = {'FLIR0635.mp4','FLIR0636.mp4','FLIR0637.mp4','FLIR0638.mp4'};

%% ============================================================
% SELECT ROI ON FIRST VIDEO
% ============================================================

firstVideo = groups(1).files{1};

if ~isfile(firstVideo)
    error('First video not found: %s', firstVideo);
end

v0 = VideoReader(firstVideo);
frame1 = readFrame(v0);

figure;
imshow(frame1);
title('Select ROI on 13 × 13 mm sample/window');
roi = drawrectangle('Color','r','LineWidth',2);
wait(roi);
roiPos = round(roi.Position);
close;

roiTable = table(roiPos(1),roiPos(2),roiPos(3),roiPos(4), ...
    'VariableNames',{'ROI_x_px','ROI_y_px','ROI_width_px','ROI_height_px'});
writetable(roiTable, fullfile(outDir,'ROI_position.csv'));

fprintf('\nROI saved in %s\n', fullfile(outDir,'ROI_position.csv'));

%% ============================================================
% FIGURE 1: ALL THERMAL RESPONSES
% ============================================================

figAll = figure('Color','w','Name','All Repeated Thermal Responses');
hold on;
grid on;

colors = lines(length(groups));
summaryRows = table();

%% ============================================================
% FIGURE 2: FLASH SIGNALS OF EACH REPETITION
% ============================================================

figFlash = figure('Color','w','Name','Flash Signals - All Repetitions');

for g = 1:length(groups)
    subplot(length(groups),1,g);
    hold on; grid on;
    title(['Flash signal: ' groups(g).name],'Interpreter','none');
    xlabel('Time [s]');
    ylabel('Flash signal [-]');
end

%% ============================================================
% MAIN LOOP
% ============================================================

for g = 1:length(groups)

    groupName = groups(g).name;
    files = groups(g).files;

    fprintf('\n====================================\n');
    fprintf('Analyzing: %s\n', groupName);
    fprintf('====================================\n');

    repData = struct([]);

    for r = 1:length(files)

        videoFile = files{r};

        if ~isfile(videoFile)
            warning('Missing video: %s. Skipping.', videoFile);
            continue;
        end

        fprintf('Processing %s\n', videoFile);

        v = VideoReader(videoFile);
        fps = v.FrameRate;
        nFrames = floor(v.Duration * fps);

        time = zeros(nFrames,1);
        rawSignal = zeros(nFrames,1);

        k = 1;

        while hasFrame(v)

            frame = readFrame(v);
            gray = double(rgb2gray(frame));

            x = roiPos(1);
            y = roiPos(2);
            w = roiPos(3);
            h = roiPos(4);

            roiFrame = gray(y:y+h-1, x:x+w-1);

            rawSignal(k) = mean(roiFrame(:));
            time(k) = v.CurrentTime;

            k = k + 1;
        end

        time = time(1:k-1);
        rawSignal = rawSignal(1:k-1);

        %% Baseline correction
        nBase = max(3, round(baselineFraction * length(rawSignal)));
        baseline = mean(rawSignal(1:nBase));
        signalBC = rawSignal - baseline;

        %% Flash signal for detection
        flashSignal = signalBC - min(signalBC);

        if max(flashSignal) > 0
            flashNorm = flashSignal ./ max(flashSignal);
        else
            flashNorm = flashSignal;
        end

        %% Detect flash start using derivative
        dSignal = gradient(signalBC, mean(diff(time)));
        [~, idxFlash] = max(dSignal);
        tFlash = time(idxFlash);

        %% Time after flash
        timeRel = time - tFlash;
        idxAfter = timeRel >= 0;

        tThermal = timeRel(idxAfter);
        thermalRaw = signalBC(idxAfter);

        %% Normalize thermal response
        thermalSmoothRaw = movmean(thermalRaw, smoothWindow);

        thermalMin = min(thermalSmoothRaw);
        thermalMax = max(thermalSmoothRaw);

        if thermalMax > thermalMin
            thermalNorm = (thermalSmoothRaw - thermalMin) ./ (thermalMax - thermalMin);
        else
            thermalNorm = thermalSmoothRaw;
        end

        %% Remove first saturated flash spike effect for thermal shape
        % This reduces artificial high initial spike variation.
        if length(thermalNorm) > smoothWindow
            thermalNorm = movmean(thermalNorm, smoothWindow);
        end

        %% Half-rise time
        S0 = mean(thermalNorm(1:min(3,length(thermalNorm))));
        Smax = max(thermalNorm);
        Shalf = S0 + 0.5*(Smax - S0);

        idxHalf = find(thermalNorm >= Shalf, 1, 'first');

        if isempty(idxHalf)
            tHalf = NaN;
            alpha = NaN;
        else
            tHalf = tThermal(idxHalf);
            alpha = 0.1388 * L^2 / tHalf;
        end

        %% Peak and heating rate
        [peakResponse, idxPeak] = max(thermalNorm);
        tPeak = tThermal(idxPeak);

        if tPeak > 0
            heatingRate = (peakResponse - S0) / tPeak;
        else
            heatingRate = NaN;
        end

        %% Save repetition structure
        repData(r).videoFile = videoFile;
        repData(r).time = tThermal;
        repData(r).thermalNorm = thermalNorm;
        repData(r).thermalRaw = thermalRaw;
        repData(r).timeOriginal = time;
        repData(r).flashNorm = flashNorm;
        repData(r).rawSignal = rawSignal;
        repData(r).tFlash = tFlash;
        repData(r).tHalf = tHalf;
        repData(r).alpha = alpha;
        repData(r).peak = peakResponse;
        repData(r).tPeak = tPeak;
        repData(r).heatingRate = heatingRate;

        %% Plot all thermal repetitions
        figure(figAll);
        plot(tThermal, thermalNorm, ...
            'Color', colors(g,:), ...
            'LineWidth', 1.2, ...
            'DisplayName', [groupName ' Rep ' num2str(r)]);

        %% Plot flash repetitions in separate window
        figure(figFlash);
        subplot(length(groups),1,g);
        plot(time, flashNorm, ...
            'LineWidth',1.2, ...
            'DisplayName',['Rep ' num2str(r)]);

        %% Save individual CSV
        curveTable = table(tThermal, thermalRaw, thermalNorm, ...
            'VariableNames',{'Time_after_flash_s','ThermalRaw_gray','ThermalNormalized'});

        [~,baseName,~] = fileparts(videoFile);
        writetable(curveTable, fullfile(outDir,[baseName '_thermal_curve.csv']));

        flashTable = table(time, rawSignal, flashNorm, ...
            'VariableNames',{'Time_s','RawSignal_gray','FlashNormalized'});
        writetable(flashTable, fullfile(outDir,[baseName '_flash_signal.csv']));

        %% Add summary row
        newRow = table({groupName}, {videoFile}, r, fps, tFlash, ...
            tHalf, alpha, peakResponse, tPeak, heatingRate, ...
            'VariableNames', {'Sample','VideoFile','Repetition','FPS', ...
            'FlashTime_s','t_half_s','Alpha_m2_s', ...
            'PeakResponse_norm','tPeak_s','HeatingRate_norm_s'});

        summaryRows = [summaryRows; newRow];

    end

    groups(g).repData = repData;
end

%% Finalize all responses figure
figure(figAll);
xlabel('Time after flash [s]');
ylabel('Normalized thermal response [-]');
title('All Repeated Thermal Responses - Configuration 1');
legend('Location','bestoutside');

saveas(figAll, fullfile(outDir,'Fig_1_all_repeated_thermal_responses.png'));
savefig(figAll, fullfile(outDir,'Fig_1_all_repeated_thermal_responses.fig'));

%% Finalize flash figure
figure(figFlash);
for g = 1:length(groups)
    subplot(length(groups),1,g);
    legend('Location','best');
end

saveas(figFlash, fullfile(outDir,'Fig_2_flash_signals_all_repetitions.png'));
savefig(figFlash, fullfile(outDir,'Fig_2_flash_signals_all_repetitions.fig'));

%% Save summary
writetable(summaryRows, fullfile(outDir,'FINAL_config1_summary_all_repetitions.csv'));

%% ============================================================
% AVERAGE CURVES WITH STANDARD DEVIATION
% ============================================================

figAvg = figure('Color','w','Name','Average Thermal Response');
hold on; grid on;

avgSummary = table();

for g = 1:length(groups)

    groupName = groups(g).name;
    repData = groups(g).repData;

    validIdx = find(arrayfun(@(s) isfield(s,'time') && ~isempty(s.time), repData));

    if isempty(validIdx)
        continue;
    end

    minEndTime = min(arrayfun(@(i) repData(i).time(end), validIdx));
    dt = median(diff(repData(validIdx(1)).time));
    tCommon = (0:dt:minEndTime)';

    Y = nan(length(tCommon), length(validIdx));

    for j = 1:length(validIdx)
        i = validIdx(j);
        Y(:,j) = interp1(repData(i).time, repData(i).thermalNorm, ...
            tCommon, 'linear', NaN);
    end

    meanCurve = mean(Y,2,'omitnan');
    stdCurve = std(Y,0,2,'omitnan');

    fill([tCommon; flipud(tCommon)], ...
        [meanCurve-stdCurve; flipud(meanCurve+stdCurve)], ...
        colors(g,:), ...
        'FaceAlpha',0.15, ...
        'EdgeColor','none', ...
        'HandleVisibility','off');

    plot(tCommon, meanCurve, ...
        'Color',colors(g,:), ...
        'LineWidth',2.5, ...
        'DisplayName',groupName);

    sampleRows = summaryRows(strcmp(summaryRows.Sample, groupName), :);

    newAvg = table({groupName}, ...
        mean(sampleRows.t_half_s,'omitnan'), std(sampleRows.t_half_s,'omitnan'), ...
        mean(sampleRows.Alpha_m2_s,'omitnan'), std(sampleRows.Alpha_m2_s,'omitnan'), ...
        mean(sampleRows.PeakResponse_norm,'omitnan'), std(sampleRows.PeakResponse_norm,'omitnan'), ...
        mean(sampleRows.HeatingRate_norm_s,'omitnan'), std(sampleRows.HeatingRate_norm_s,'omitnan'), ...
        'VariableNames', {'Sample','Mean_t_half_s','Std_t_half_s', ...
        'Mean_alpha_m2_s','Std_alpha_m2_s', ...
        'Mean_peak_norm','Std_peak_norm', ...
        'Mean_heating_rate','Std_heating_rate'});

    avgSummary = [avgSummary; newAvg];

    avgCurveTable = table(tCommon, meanCurve, stdCurve, ...
        'VariableNames',{'Time_after_flash_s','MeanThermalResponse','StdThermalResponse'});

    writetable(avgCurveTable, fullfile(outDir,[groupName '_average_curve.csv']));

end

xlabel('Time after flash [s]');
ylabel('Normalized thermal response [-]');
title('Average Thermal Response - Configuration 1');
legend('Location','best');

saveas(figAvg, fullfile(outDir,'Fig_3_average_thermal_response.png'));
savefig(figAvg, fullfile(outDir,'Fig_3_average_thermal_response.fig'));

writetable(avgSummary, fullfile(outDir,'FINAL_config1_average_summary.csv'));

%% ============================================================
% BAR PLOTS
% ============================================================

figBar = figure('Color','w','Name','Thermal Parameters Comparison');

subplot(2,2,1)
bar(categorical(avgSummary.Sample), avgSummary.Mean_t_half_s);
hold on;
errorbar(categorical(avgSummary.Sample), avgSummary.Mean_t_half_s, ...
    avgSummary.Std_t_half_s, 'k.', 'LineWidth',1.2);
ylabel('t_{1/2} [s]');
title('Half-rise Time');
grid on;

subplot(2,2,2)
bar(categorical(avgSummary.Sample), avgSummary.Mean_alpha_m2_s);
hold on;
errorbar(categorical(avgSummary.Sample), avgSummary.Mean_alpha_m2_s, ...
    avgSummary.Std_alpha_m2_s, 'k.', 'LineWidth',1.2);
ylabel('\alpha [m^2/s]');
title('Effective Thermal Diffusivity');
grid on;

subplot(2,2,3)
bar(categorical(avgSummary.Sample), avgSummary.Mean_peak_norm);
hold on;
errorbar(categorical(avgSummary.Sample), avgSummary.Mean_peak_norm, ...
    avgSummary.Std_peak_norm, 'k.', 'LineWidth',1.2);
ylabel('Peak response [-]');
title('Peak Thermal Response');
grid on;

subplot(2,2,4)
bar(categorical(avgSummary.Sample), avgSummary.Mean_heating_rate);
hold on;
errorbar(categorical(avgSummary.Sample), avgSummary.Mean_heating_rate, ...
    avgSummary.Std_heating_rate, 'k.', 'LineWidth',1.2);
ylabel('Heating rate [-/s]');
title('Initial Heating Rate');
grid on;

saveas(figBar, fullfile(outDir,'Fig_4_bar_parameter_comparison.png'));
savefig(figBar, fullfile(outDir,'Fig_4_bar_parameter_comparison.fig'));

fprintf('\n============================================\n');
fprintf('CONFIGURATION 1 ANALYSIS COMPLETE\n');
fprintf('All results saved in folder: %s\n', outDir);
fprintf('============================================\n'); 