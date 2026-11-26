clc; clear; close all;

%% ============================================================
% FLIR FLASH THERMAL ANALYSIS
% Config 1 or Config 2 selection
% Glass, ITO, PVK semitransparent, PVK opaque
% ============================================================

%% ---------------- SELECT CONFIGURATION ----------------
configChoice = menu('Select flash configuration', ...
    'Config 1: Yellow = 8, Green = 1/1', ...
    'Config 2: Yellow = 4, Green = 1/16');

if configChoice == 1
    configName = 'config_1';
    outDir = 'results_config_1';

    groups(1).name = 'Glass';
    groups(1).files = {'FLIR0626.mp4','FLIR0627.mp4','FLIR0628.mp4'};

    groups(2).name = 'ITO';
    groups(2).files = {'FLIR0629.mp4','FLIR0630.mp4','FLIR0631.mp4'};

    groups(3).name = 'PVK_semitransparent';
    groups(3).files = {'FLIR0632.mp4','FLIR0633.mp4','FLIR0634.mp4'};

    groups(4).name = 'PVK_opaque';
    groups(4).files = {'FLIR0635.mp4','FLIR0636.mp4','FLIR0637.mp4'};

elseif configChoice == 2
    configName = 'config_2';
    outDir = 'results_config_2';

    groups(1).name = 'PVK_opaque';
    groups(1).files = {'FLIR0639.mp4','FLIR0640.mp4','FLIR0641.mp4'};

    groups(2).name = 'PVK_semitransparent';
    groups(2).files = {'FLIR0642.mp4','FLIR0643.mp4','FLIR0644.mp4'};

    groups(3).name = 'ITO';
    groups(3).files = {'FLIR0645.mp4','FLIR0646.mp4','FLIR0647.mp4'};

    groups(4).name = 'Glass';
    groups(4).files = {'FLIR0648.mp4','FLIR0649.mp4','FLIR0650.mp4'};

else
    error('No configuration selected.');
end

if ~exist(outDir,'dir')
    mkdir(outDir);
end

%% ---------------- USER SETTINGS ----------------
L = 1.1e-3;              % effective sample/substrate thickness [m]
smoothWindow = 7;        % smoothing window
baselineFraction = 0.10; % first 10% used as baseline
flashWindow_s = 0.30;    % flash plot window after flash [s]
fitStart_s = 0.05;       % ignore early flash/reflection zone [s]

%% ============================================================
% ROI SELECTION PER SAMPLE GROUP
% ============================================================

roiTableAll = table();

for g = 1:length(groups)

    firstVideo = groups(g).files{1};

    if ~isfile(firstVideo)
        error('Missing video: %s', firstVideo);
    end

    v = VideoReader(firstVideo);
    frame = readFrame(v);

    figure('Color','w');
    imshow(frame);
    title(['Select fixed ROI for: ' groups(g).name], 'Interpreter','none');

    roi = drawrectangle('Color','r','LineWidth',2);
    wait(roi);

    groups(g).roiPos = round(roi.Position);
    close;

    roiRow = table({groups(g).name}, groups(g).roiPos(1), groups(g).roiPos(2), ...
        groups(g).roiPos(3), groups(g).roiPos(4), ...
        'VariableNames',{'Sample','ROI_x','ROI_y','ROI_width','ROI_height'});

    roiTableAll = [roiTableAll; roiRow];
end

writetable(roiTableAll, fullfile(outDir,'ROI_positions_each_sample.csv'));

%% ============================================================
% FIGURES
% ============================================================

colors = lines(length(groups));
summaryRows = table();

figThermalAll = figure('Color','w','Name','All Thermal Responses');
hold on; grid on;

figFlashAll = figure('Color','w','Name','Flash Signals All Repetitions');

for g = 1:length(groups)
    subplot(length(groups),1,g);
    hold on; grid on;
    title(['Flash signal: ' groups(g).name], 'Interpreter','none');
    xlabel('Time after flash [s]');
    ylabel('Flash intensity [-]');
end

%% ============================================================
% MAIN ANALYSIS LOOP
% ============================================================

for g = 1:length(groups)

    groupName = groups(g).name;
    files = groups(g).files;
    roiPos = groups(g).roiPos;

    repData = struct([]);

    for r = 1:length(files)

        videoFile = files{r};

        if ~isfile(videoFile)
            warning('Missing: %s', videoFile);
            continue;
        end

        fprintf('\nProcessing: %s | %s | Rep %d\n', configName, groupName, r);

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

        %% Flash detection
        dSignal = gradient(signalBC, mean(diff(time)));
        [~,idxFlash] = max(dSignal);
        tFlash = time(idxFlash);

        timeRel = time - tFlash;

        %% Flash signal
        flashRaw = signalBC - min(signalBC);
        if max(flashRaw) > 0
            flashNorm = flashRaw ./ max(flashRaw);
        else
            flashNorm = flashRaw;
        end

        idxFlashWindow = timeRel >= 0 & timeRel <= flashWindow_s;

        %% Thermal response after flash/reflection
        idxThermal = timeRel >= fitStart_s;

        tThermal = timeRel(idxThermal);
        thermalRaw = signalBC(idxThermal);

        thermalSmooth = movmean(thermalRaw, smoothWindow);

        thermalMin = min(thermalSmooth);
        thermalMax = max(thermalSmooth);

        if thermalMax > thermalMin
            thermalNorm = (thermalSmooth - thermalMin) ./ (thermalMax - thermalMin);
        else
            thermalNorm = thermalSmooth;
        end

        %% t1/2
        S0 = mean(thermalNorm(1:min(3,length(thermalNorm))));
        Smax = max(thermalNorm);
        Shalf = S0 + 0.5*(Smax - S0);

        idxHalf = find(thermalNorm >= Shalf,1,'first');

        if isempty(idxHalf)
            tHalf = NaN;
            alpha = NaN;
        else
            tHalf = tThermal(idxHalf);
            alpha = 0.1388 * L^2 / tHalf;
        end

        %% Peak and heating rate
        [peakResponse,idxPeak] = max(thermalNorm);
        tPeak = tThermal(idxPeak);

        if tPeak > 0
            heatingRate = (peakResponse - S0)/tPeak;
        else
            heatingRate = NaN;
        end

        %% Store
        repData(r).timeThermal = tThermal;
        repData(r).thermalNorm = thermalNorm;
        repData(r).thermalRaw = thermalRaw;
        repData(r).timeRel = timeRel;
        repData(r).flashNorm = flashNorm;
        repData(r).rawSignal = rawSignal;
        repData(r).tFlash = tFlash;
        repData(r).tHalf = tHalf;
        repData(r).alpha = alpha;
        repData(r).peak = peakResponse;
        repData(r).tPeak = tPeak;
        repData(r).heatingRate = heatingRate;

        %% Plot all thermal responses
        figure(figThermalAll);
        plot(tThermal, thermalNorm, ...
            'Color',colors(g,:), ...
            'LineWidth',1.2, ...
            'DisplayName',[groupName ' Rep ' num2str(r)]);

        %% Plot flash signals
        figure(figFlashAll);
        subplot(length(groups),1,g);
        plot(timeRel(idxFlashWindow), flashNorm(idxFlashWindow), ...
            'LineWidth',1.3, ...
            'DisplayName',['Rep ' num2str(r)]);
        xline(0,'--k','Flash');

        %% Save individual CSV files
        [~,baseName,~] = fileparts(videoFile);

        thermalTable = table(tThermal, thermalRaw, thermalNorm, ...
            'VariableNames',{'Time_after_flash_s','ThermalRaw_gray','ThermalNormalized'});

        writetable(thermalTable, fullfile(outDir,[baseName '_thermal_response.csv']));

        flashTable = table(timeRel, rawSignal, flashNorm, ...
            'VariableNames',{'Time_relative_s','RawSignal_gray','FlashNormalized'});

        writetable(flashTable, fullfile(outDir,[baseName '_flash_signal.csv']));

        %% Summary row
        newRow = table({configName},{groupName},{videoFile},r,fps,tFlash,tHalf,alpha, ...
            peakResponse,tPeak,heatingRate, ...
            'VariableNames',{'Configuration','Sample','VideoFile','Repetition','FPS', ...
            'FlashStart_s','t_half_s','Alpha_m2_s', ...
            'PeakResponse','tPeak_s','HeatingRate'});

        summaryRows = [summaryRows; newRow];

    end

    groups(g).repData = repData;
end

%% ============================================================
% FINALIZE FIGURES
% ============================================================

figure(figThermalAll);
xlabel('Time after flash [s]');
ylabel('Normalized thermal response [-]');
title(['All repeated thermal responses - ' configName], 'Interpreter','none');
legend('Location','bestoutside');

saveas(figThermalAll, fullfile(outDir,'Fig_all_repeated_thermal_responses.png'));
savefig(figThermalAll, fullfile(outDir,'Fig_all_repeated_thermal_responses.fig'));

figure(figFlashAll);
for g = 1:length(groups)
    subplot(length(groups),1,g);
    legend('Location','best');
end

saveas(figFlashAll, fullfile(outDir,'Fig_flash_signals_all_repetitions.png'));
savefig(figFlashAll, fullfile(outDir,'Fig_flash_signals_all_repetitions.fig'));

%% ============================================================
% AVERAGE THERMAL RESPONSE PER SAMPLE
% ============================================================

figAvg = figure('Color','w','Name','Average Thermal Response');
hold on; grid on;

avgSummary = table();

for g = 1:length(groups)

    groupName = groups(g).name;
    repData = groups(g).repData;

    validIdx = find(arrayfun(@(s) isfield(s,'timeThermal') && ...
        ~isempty(s.timeThermal), repData));

    if isempty(validIdx)
        continue;
    end

    minEnd = min(arrayfun(@(i) repData(i).timeThermal(end), validIdx));
    dt = median(diff(repData(validIdx(1)).timeThermal));

    tCommon = (fitStart_s:dt:minEnd)';

    Y = nan(length(tCommon),length(validIdx));

    for j = 1:length(validIdx)
        i = validIdx(j);
        Y(:,j) = interp1(repData(i).timeThermal, ...
            repData(i).thermalNorm, tCommon, 'linear', NaN);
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

    sampleRows = summaryRows(strcmp(summaryRows.Sample,groupName),:);

    newAvg = table({configName},{groupName}, ...
        mean(sampleRows.t_half_s,'omitnan'), std(sampleRows.t_half_s,'omitnan'), ...
        mean(sampleRows.Alpha_m2_s,'omitnan'), std(sampleRows.Alpha_m2_s,'omitnan'), ...
        mean(sampleRows.PeakResponse,'omitnan'), std(sampleRows.PeakResponse,'omitnan'), ...
        mean(sampleRows.HeatingRate,'omitnan'), std(sampleRows.HeatingRate,'omitnan'), ...
        'VariableNames',{'Configuration','Sample','Mean_t_half_s','Std_t_half_s', ...
        'Mean_alpha_m2_s','Std_alpha_m2_s', ...
        'Mean_peak','Std_peak','Mean_heating_rate','Std_heating_rate'});

    avgSummary = [avgSummary; newAvg];

    avgCurveTable = table(tCommon, meanCurve, stdCurve, ...
        'VariableNames',{'Time_after_flash_s','MeanThermalResponse','StdThermalResponse'});

    writetable(avgCurveTable, fullfile(outDir,[groupName '_average_curve.csv']));
end

xlabel('Time after flash [s]');
ylabel('Normalized thermal response [-]');
title(['Average thermal response per sample - ' configName], 'Interpreter','none');
legend('Location','best');

saveas(figAvg, fullfile(outDir,'Fig_average_thermal_response.png'));
savefig(figAvg, fullfile(outDir,'Fig_average_thermal_response.fig'));

%% ============================================================
% BAR FIGURE
% ============================================================

figBar = figure('Color','w','Name','Thermal Parameters');

subplot(2,2,1)
bar(categorical(avgSummary.Sample), avgSummary.Mean_t_half_s);
hold on;
errorbar(categorical(avgSummary.Sample),avgSummary.Mean_t_half_s, ...
    avgSummary.Std_t_half_s,'k.','LineWidth',1.2);
ylabel('t_{1/2} [s]');
title('Half-rise time');
grid on;

subplot(2,2,2)
bar(categorical(avgSummary.Sample), avgSummary.Mean_alpha_m2_s);
hold on;
errorbar(categorical(avgSummary.Sample),avgSummary.Mean_alpha_m2_s, ...
    avgSummary.Std_alpha_m2_s,'k.','LineWidth',1.2);
ylabel('\alpha [m^2/s]');
title('Effective diffusivity');
grid on;

subplot(2,2,3)
bar(categorical(avgSummary.Sample), avgSummary.Mean_peak);
hold on;
errorbar(categorical(avgSummary.Sample),avgSummary.Mean_peak, ...
    avgSummary.Std_peak,'k.','LineWidth',1.2);
ylabel('Peak response [-]');
title('Peak thermal response');
grid on;

subplot(2,2,4)
bar(categorical(avgSummary.Sample), avgSummary.Mean_heating_rate);
hold on;
errorbar(categorical(avgSummary.Sample),avgSummary.Mean_heating_rate, ...
    avgSummary.Std_heating_rate,'k.','LineWidth',1.2);
ylabel('Heating rate [-/s]');
title('Initial heating rate');
grid on;

saveas(figBar, fullfile(outDir,'Fig_bar_thermal_parameters.png'));
savefig(figBar, fullfile(outDir,'Fig_bar_thermal_parameters.fig'));

%% ============================================================
% SAVE TABLES
% ============================================================

writetable(summaryRows, fullfile(outDir,'summary_all_repetitions.csv'));
writetable(avgSummary, fullfile(outDir,'summary_average_samples.csv'));

fprintf('\nAnalysis complete.\n');
fprintf('Configuration: %s\n', configName);
fprintf('Results saved in folder: %s\n', outDir);