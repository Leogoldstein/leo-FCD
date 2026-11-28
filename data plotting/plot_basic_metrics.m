function figs = plot_basic_metrics( ...
        selected_groups, ...
        include_electroporated, ...
        output_folders_type, ...
        output_folders_line, ...
        output_folders_animal, ...
        legend_table)
%PLOT_BASIC_METRICS Figures de metriques GCaMP par type et lignee.
%
% Mesures disponibles dans results_analysis :
%   - Activity frequency
%   - Maximum pairwise Pearson correlation
%   - Coupling to population mean (max |r|, +/- 0.5 s)
%   - SCE frequency (/min)
%   - Mean % time in sustained state
%   - Correlation: sustained-state time fraction vs motion modulation index
%   - Correlation: number of SCEs vs motion modulation index
%   - Motion modulation index
%
% IMPORTANT :
% - Les cellules electroporees / blue sont ignorees dans cette fonction.
% - include_electroporated est conserve uniquement pour compatibilite.
% - Aucune figure autonome par animal n'est generee.
% - Les figures type/line deja presentes sont ignorees. Les figures
%   combined_types sont regenerees pour actualiser leur presentation.
% - Les recordings avec crise epileptique sont marques par un asterisque rouge.
% - Dans les figures combined_types, ils restent visibles sous forme
%   d'etoiles rouges et ne participent pas aux violons.
%
% ENTREES :
%   output_folders_type{t}             -> dossier racine du type
%   output_folders_line{t}{l}          -> dossier racine de la lignee
%   output_folders_animal              -> conserve pour compatibilite, non utilise
%   legend_table                       -> table issue de plot_selected_groups_overview
%
% SORTIE :
%   figs.(type).type.(metric)
%   figs.(type).line.(line_key).(metric)
%
% Organisation des figures :
%   - ordre lignee : une figure par metrique, moyenne globale + individuelles
%   - ordre type   : figure standard conservee par type.
%   - combined_types : conservation a l'identique des trajectoires
%     individuelles superposees (FCD en haut, SHAM en bas) a gauche.
%   - A droite : SHAM puis FCD avant P60, puis SHAM puis FCD >= P60,
%     avec une moyenne par animal (1 point par animal par periode).
%   - Les recordings sont visibles en petits cercles vides de meme couleur.
%   - Les enregistrements avec crise restent visibles en etoile rouge,
%     mais sont exclus des moyennes animales et des violons.
%   - La correspondance Age/date/TSeries est exportee dans une annexe distincte.
%   - Grandes polices pour lecture de figures et diaporamas.
%
% Pour l'ordre lignee, les medianes individuelles sont colorees par animal,
% reliees entre tous leurs ages mesures (meme non contigus), avec une legende par animal.
% Leurs SEM sont representes par des bandeaux semi-transparents.
    figs = struct();
    if nargin < 1 || isempty(selected_groups)
        return;
    end
    if nargin < 2
        include_electroporated = false; %#ok<NASGU>
    end
    if nargin < 4 || isempty(output_folders_line)
        error('output_folders_line must be provided.');
    end
    if nargin < 3 || isempty(output_folders_type)
        error('output_folders_type must be provided.');
    end
    if nargin < 5
        output_folders_animal = []; %#ok<NASGU>
    end
    if nargin < 6 || isempty(legend_table)
        legend_table = initialize_empty_legend_table();
    end
    if ~isstruct(selected_groups)
        error('selected_groups must be a structure.');
    end
    defs = gcamp_metric_definitions();
    combined_type_data = repmat(struct( ...
        'Name','', ...
        'Folder','', ...
        'Records',[], ...
        'Ages',[]),0,1);
    type_names = fieldnames(selected_groups);
    for t = 1:numel(type_names)
        current_type = type_names{t};
        groups = selected_groups.(current_type);
        if isempty(groups)
            continue;
        end
        if t > numel(output_folders_type)
            warning('Missing output_folders_type for type %s.', current_type);
            continue;
        end
        type_folder = output_folders_type{t};
        if isempty(type_folder)
            warning('Empty output folder for type %s.', current_type);
            continue;
        end
        if exist(type_folder,'dir') ~= 7
            mkdir(type_folder);
        end
        delete_legacy_state_figures(type_folder);
        line_values = strings(numel(groups),1);
        for k = 1:numel(groups)
            if isfield(groups(k),'line') && ~isempty(groups(k).line)
                line_values(k) = string(groups(k).line);
            end
        end
        unique_lines = unique(line_values,'stable');
        unique_lines(strlength(unique_lines)==0) = [];
        %==============================================================%
        % TYPE-LEVEL FIGURES
        %==============================================================%
        type_records = collect_basic_metric_records(groups);
        if ~isempty(type_records)
            type_records = type_records(isfinite([type_records.AgeValue]));
            if ~isempty(type_records)
                [~,order_idx] = sort([type_records.AgeValue]);
                type_records = type_records(order_idx);
                type_ages = unique([type_records.AgeValue],'sorted');
                combined_type_data(end+1,1) = struct( ...
                    'Name',current_type, ...
                    'Folder',type_folder, ...
                    'Records',type_records, ...
                    'Ages',type_ages); %#ok<AGROW>
                for metric_idx = 1:numel(defs)
                    def = defs(metric_idx);
                    filename = sprintf('%s_%s_type_means_by_age.png', ...
                        sanitize_filename_basic_metrics(current_type), def.Field);
                    out_path = fullfile(type_folder, filename);
                    type_key = matlab.lang.makeValidName(current_type);
                    figs.(type_key).type.(def.Field) = out_path;
                    if exist(out_path,'file') == 2
                        fprintf('Figure already exists, skipped: %s\n',out_path);
                        continue;
                    end
                    try
                        figHandle = make_metric_figure( ...
                            type_records, type_ages, def, 'type', ...
                            current_type, '', '', legend_table);
                        if ~isempty(figHandle)
                            save_figure_png(figHandle, type_folder, filename);
                            if isgraphics(figHandle)
                                close(figHandle);
                            end
                        end
                    catch ME
                        warning('Type figure %s | %s: %s', ...
                            current_type, def.Field, ME.message);
                    end
                end
                corr_filename = sprintf('%s_MotionCorrelations_type.png', ...
                    sanitize_filename_basic_metrics(current_type));
                corr_out_path = fullfile(type_folder,corr_filename);
                type_key = matlab.lang.makeValidName(current_type);
                figs.(type_key).type.MotionCorrelations = corr_out_path;
                if exist(corr_out_path,'file') ~= 2
                    corrFig = [];
                    try
                        corrFig = make_motion_correlation_figure( ...
                            type_records,'type',current_type,'',legend_table);
                        if ~isempty(corrFig)
                            save_figure_png(corrFig,type_folder,corr_filename);
                        end
                    catch ME
                        warning('Type MotionCorrelations %s: %s',current_type,ME.message);
                    end
                    if ~isempty(corrFig) && isgraphics(corrFig)
                        close(corrFig);
                    end
                else
                    fprintf('Figure already exists, skipped: %s\n',corr_out_path);
                end
            end
        end
        %==============================================================%
        % LINE-LEVEL FIGURES
        %==============================================================%
        for l = 1:numel(unique_lines)
            current_line = char(unique_lines(l));
            line_mask = line_values == unique_lines(l);
            line_groups = groups(line_mask);
            if isempty(line_groups)
                continue;
            end
            if t > numel(output_folders_line) || l > numel(output_folders_line{t})
                warning('Missing output folder for %s | %s.', current_type, current_line);
                continue;
            end
            line_folder = output_folders_line{t}{l};
            if isempty(line_folder)
                warning('Empty output folder for %s | %s.', current_type, current_line);
                continue;
            end
            if exist(line_folder,'dir') ~= 7
                mkdir(line_folder);
            end
            delete_legacy_state_figures(line_folder);
            line_records = collect_basic_metric_records(line_groups);
            if isempty(line_records)
                continue;
            end
            line_records = line_records(isfinite([line_records.AgeValue]));
            if isempty(line_records)
                continue;
            end
            [~,order_idx] = sort([line_records.AgeValue]);
            line_records = line_records(order_idx);
            line_ages = unique([line_records.AgeValue],'sorted');
            line_key = matlab.lang.makeValidName(current_line);
            for metric_idx = 1:numel(defs)
                def = defs(metric_idx);
                filename = sprintf('%s_%s_%s_line_means_by_age.png', ...
                    sanitize_filename_basic_metrics(current_type), ...
                    sanitize_filename_basic_metrics(current_line), ...
                    def.Field);
                out_path = fullfile(line_folder, filename);
                figs.(matlab.lang.makeValidName(current_type)).line.(line_key).(def.Field) = out_path;
                if exist(out_path,'file') == 2
                    fprintf('Figure already exists, skipped: %s\n',out_path);
                    continue;
                end
                try
                    figHandle = make_metric_figure( ...
                        line_records, line_ages, def, 'line', ...
                        current_type, current_line, '', legend_table);
                    if ~isempty(figHandle)
                        save_figure_png(figHandle, line_folder, filename);
                        if isgraphics(figHandle)
                            close(figHandle);
                        end
                    end
                catch ME
                    warning('Line figure %s | %s | %s: %s', ...
                        current_type, current_line, def.Field, ME.message);
                end
            end
            corr_filename = sprintf('%s_%s_MotionCorrelations_line.png', ...
                sanitize_filename_basic_metrics(current_type), ...
                sanitize_filename_basic_metrics(current_line));
            corr_out_path = fullfile(line_folder,corr_filename);
            figs.(matlab.lang.makeValidName(current_type)).line.(line_key).MotionCorrelations = corr_out_path;
            if exist(corr_out_path,'file') ~= 2
                corrFig = [];
                try
                    corrFig = make_motion_correlation_figure( ...
                        line_records,'line',current_type,current_line,legend_table);
                    if ~isempty(corrFig)
                        save_figure_png(corrFig,line_folder,corr_filename);
                    end
                catch ME
                    warning('Line MotionCorrelations %s | %s: %s', ...
                        current_type,current_line,ME.message);
                end
                if ~isempty(corrFig) && isgraphics(corrFig)
                    close(corrFig);
                end
            else
                fprintf('Figure already exists, skipped: %s\n',corr_out_path);
            end
        end
    end
    if numel(combined_type_data) > 1
        combined_folder = get_combined_type_output_folder(output_folders_type);
        if exist(combined_folder,'dir') ~= 7
            mkdir(combined_folder);
        end
        delete_legacy_state_figures(combined_folder);
        % Les anciennes figures multi-panneaux sont supprimees pour ne
        % conserver que la nouvelle figure combinee par metrique.
        delete_legacy_multi_type_metric_figures(combined_folder);
        for metric_idx = 1:numel(defs)
            def = defs(metric_idx);
            filename = sprintf('multi_type_%s_trajectories_and_P60_violins.png',def.Field);
            out_path = fullfile(combined_folder,filename);
            figs.multi_type.(def.Field) = out_path;
            % Recreate combined figures when their presentation changes.
            % The type-level and line-level figures keep their skip behavior.
            figHandle = [];
            try
                figHandle = make_multi_type_metric_figure( ...
                    combined_type_data,def,legend_table);
                if ~isempty(figHandle)
                    save_figure_png(figHandle,combined_folder,filename);
                end
            catch ME
                warning('Multi-type figure | %s: %s',def.Field,ME.message);
            end
            if ~isempty(figHandle) && isgraphics(figHandle)
                close(figHandle);
            end
        end
        % Single annex for all metrics: Age / date / TSeries correspondence.
        % This content is no longer embedded in the combined metric figures.
        appendix_filename = 'multi_type_Age_Date_TSeries_correspondence.png';
        appendix_path = fullfile(combined_folder,appendix_filename);
        figs.multi_type.AgeDateTSeriesCorrespondence = appendix_path;
        appendix_fig = [];
        try
            appendix_fig = make_combined_type_correspondence_appendix( ...
                combined_type_data,legend_table);
            if ~isempty(appendix_fig)
                save_figure_png(appendix_fig,combined_folder,appendix_filename);
            end
        catch ME
            warning('Multi-type Age/date/TSeries appendix: %s',ME.message);
        end
        if ~isempty(appendix_fig) && isgraphics(appendix_fig)
            close(appendix_fig);
        end

        old_multi_motion_corr = fullfile(combined_folder,'multi_type_MotionCorrelations_comparison.png');
        if exist(old_multi_motion_corr,'file') == 2
            try
                delete(old_multi_motion_corr);
                fprintf('Removed obsolete multi-type motion correlation figure: %s\n',old_multi_motion_corr);
            catch ME
                warning('Impossible de supprimer %s : %s',old_multi_motion_corr,ME.message);
            end
        end
    end
end
%==========================================================================
% FIGURE MULTI-TYPES : deux subplots de trajectoires individuels a gauche
% et synthese par violin plots (avant/depuis P60) a droite.
% Une observation du violon = une moyenne par animal et par periode.
% Les crises restent indiquees et ne rentrent pas dans les violons.
%==========================================================================
function figHandle = make_multi_type_metric_figure(type_data,def,legend_table)
    figHandle = [];
    if nargin < 1 || numel(type_data) < 2 || isempty(def)
        return;
    end
    nTypes = numel(type_data);
    all_ages = [];
    for i = 1:nTypes
        if ~isempty(type_data(i).Ages)
            all_ages = [all_ages;type_data(i).Ages(:)]; %#ok<AGROW>
        end
    end
    all_ages = unique(all_ages(isfinite(all_ages)),'sorted');
    if isempty(all_ages)
        return;
    end
    fcd_idx = find(strcmpi(string({type_data.Name}),'FCD'),1,'first');
    sham_idx = find(strcmpi(string({type_data.Name}),'SHAM'),1,'first');
    if isempty(fcd_idx)
        fcd_idx = 1;
    end
    if isempty(sham_idx)
        remaining_idx = setdiff(1:nTypes,fcd_idx,'stable');
        if ~isempty(remaining_idx)
            sham_idx = remaining_idx(1);
        else
            sham_idx = fcd_idx;
        end
    end
    figHandle = figure('Color','w', ...
        'Name',sprintf('multi_type_%s_trajectories_and_P60_violins',def.Field), ...
        'Units','pixels','Position',[30 30 3000 1700]);
    tl = tiledlayout(figHandle,2,2,'TileSpacing','loose','Padding','compact');
    % Reserve a larger bottom margin for rotated age ticks and SHAM X-label.
    % With 19-pt labels, the former 0.065 bottom margin clipped 'Age'.
    tl.Position = [0.035 0.16 0.94 0.79];
    ax_fcd = nexttile(tl,1);
    hold(ax_fcd,'on');
    plot_multi_type_individual_trajectories_with_legend_table( ...
        ax_fcd,type_data(fcd_idx),def,legend_table);
    fcd_ages = type_data(fcd_idx).Ages;
    if isempty(fcd_ages)
        fcd_ages = all_ages;
    end
    format_individual_age_axis_common(ax_fcd,all_ages);
    set(ax_fcd,'FontSize',16);
    ylabel(ax_fcd,def.Unit,'Interpreter','none','FontWeight','bold','FontSize',19);
    xlabel(ax_fcd,'Age','FontWeight','bold','FontSize',19);
    title(ax_fcd,sprintf('%s | individual trajectories | mean +/- SEM', ...
        char(string(type_data(fcd_idx).Name))), ...
        'Interpreter','none','FontWeight','bold','FontSize',22);
    grid(ax_fcd,'off');
    box(ax_fcd,'off');
    ax_sham = nexttile(tl,3);
    hold(ax_sham,'on');
    plot_multi_type_individual_trajectories_with_legend_table( ...
        ax_sham,type_data(sham_idx),def,legend_table);
    sham_ages = type_data(sham_idx).Ages;
    if isempty(sham_ages)
        sham_ages = all_ages;
    end
    format_individual_age_axis_common(ax_sham,all_ages);
    set(ax_sham,'FontSize',16);
    ylabel(ax_sham,def.Unit,'Interpreter','none','FontWeight','bold','FontSize',19);
    xlabel(ax_sham,'Age','FontWeight','bold','FontSize',19);
    title(ax_sham,sprintf('%s | individual trajectories | mean +/- SEM', ...
        char(string(type_data(sham_idx).Name))), ...
        'Interpreter','none','FontWeight','bold','FontSize',22);
    grid(ax_sham,'off');
    box(ax_sham,'off');
    linkaxes([ax_fcd ax_sham],'x');
    ax_summary = nexttile(tl,2,[2 1]);
    hold(ax_summary,'on');
    plot_multi_type_period_violin_panel(ax_summary,type_data,def,legend_table,60);
    synchronize_three_combined_type_y_axes(ax_fcd,ax_sham,ax_summary);
end

function plot_multi_type_period_violin_panel(ax,type_data,def,legend_table,threshold)
    % Period-first display: SHAM / FCD before P60, then SHAM / FCD >= P60.
    % Each violin uses one non-seizure mean per animal and per period.
    % Raw recordings remain visible as small hollow circles.

    names = upper(strtrim(string({type_data.Name})));
    ordered_idx = [find(names == "SHAM"), find(names == "FCD")];
    other_idx = setdiff(1:numel(type_data),ordered_idx,'stable');
    ordered_data = type_data([ordered_idx(:).' other_idx]);
    nTypes = numel(ordered_data);
    nPeriods = 2;
    groups = cell(nTypes,nPeriods);

    for i = 1:nTypes
        type_name = char(string(ordered_data(i).Name));
        records = ordered_data(i).Records;
        for p = 1:nPeriods
            groups{i,p} = collect_period_points_for_multi_type( ...
                records,def.Field,legend_table,type_name,p,threshold);
        end
    end

    % With SHAM and FCD: x = [1 2 | 4 5].
    % XTickLabels are ALWAYS one-line type names: no parsing of n=... as ticks.
    pos = zeros(nTypes,nPeriods);
    ticks = zeros(1,nTypes*nPeriods);
    labels = cell(1,nTypes*nPeriods);
    all_values = zeros(0,1);
    n_by_group = zeros(nTypes,nPeriods);
    group_max = nan(nTypes,nPeriods);
    tick_idx = 0;

    for p = 1:nPeriods
        for i = 1:nTypes
            type_name = char(string(ordered_data(i).Name));
            type_color = get_type_overlap_color(type_name,i,nTypes);
            x0 = (p-1)*(nTypes+1)+i;
            pos(i,p) = x0;
            tick_idx = tick_idx+1;
            ticks(tick_idx) = x0;
            labels{tick_idx} = type_name;

            animals = groups{i,p};
            animal_means = [animals.MeanValue];
            animal_means = animal_means(isfinite(animal_means));
            n_by_group(i,p) = numel(animal_means);

            if p == 1
                face_color = lighten_color(type_color,0.52);
            else
                face_color = lighten_color(type_color,0.18);
            end
            draw_simple_violin(ax,x0,animal_means,face_color);
            recording_values = plot_colored_period_points(ax,x0,animals);
            all_values = [all_values; recording_values(:); animal_means(:)]; %#ok<AGROW>

            % Place n above the violin (animal means), not above seizures.
            if ~isempty(animal_means)
                group_max(i,p) = max(animal_means);
            end
        end
    end

    all_values = all_values(isfinite(all_values));
    if isempty(all_values)
        all_values = [0; 1];
    end
    ymin = min(all_values);
    ymax = max(all_values);
    yrange = ymax-ymin;
    if yrange <= eps(max(abs([ymin ymax])))
        yrange = max(abs(ymax)*0.2,0.05);
    end

    ylim(ax,[ymin-0.10*yrange, ymax+0.28*yrange]);
    xlim(ax,[0.35,pos(end,end)+0.65]);
    set(ax,'XTick',ticks, ...
        'XTickLabel',labels, ...
        'TickDir','out', ...
        'FontSize',17, ...
        'TickLabelInterpreter','none');

    % n refers to distinct animals contributing to each violin, not sessions.
    for p = 1:nPeriods
        for i = 1:nTypes
            if n_by_group(i,p) == 0 || ~isfinite(group_max(i,p))
                continue;
            end
            text(ax,pos(i,p),group_max(i,p)+0.045*yrange, ...
                sprintf('n = %d',n_by_group(i,p)), ...
                'HorizontalAlignment','center', ...
                'VerticalAlignment','bottom', ...
                'FontWeight','bold','FontSize',16, ...
                'Interpreter','none','HandleVisibility','off');
        end
    end

    % Period headers are normalized to the axis position. They remain
    % at the top even after synchronization of the three Y axes.
    xl = xlim(ax);
    header_labels = {sprintf('Before P%d',threshold), ...
                     sprintf('P%d and later',threshold)};
    for p = 1:nPeriods
        group_center = mean(pos(:,p));
        normalized_x = (group_center-xl(1))/(xl(2)-xl(1));
        text(ax,normalized_x,0.96,header_labels{p}, ...
            'Units','normalized', ...
            'HorizontalAlignment','center', ...
            'VerticalAlignment','top', ...
            'FontWeight','bold','FontSize',20, ...
            'Interpreter','none','HandleVisibility','off');
    end

    if nPeriods >= 2
        boundary_x = (pos(end,1)+pos(1,2))/2;
        xline(ax,boundary_x,':', ...
            'Color',[0.84 0.84 0.84], ...
            'LineWidth',1.0,'HandleVisibility','off');
    end

    ylabel(ax,def.Unit,'Interpreter','none', ...
        'FontWeight','bold','FontSize',19);
    xlabel(ax,'Animal type by age period','FontWeight','bold','FontSize',19);
    title(ax,sprintf('%s | before vs after P60',def.Name), ...
        'Interpreter','none','FontWeight','bold','FontSize',22);
    grid(ax,'off');
    box(ax,'off');

    % No legend here: colors identify animals, already listed on the left.
end

function synchronize_three_combined_type_y_axes(ax1,ax2,ax3)
    axes_list = [ax1 ax2 ax3];
    valid_axes = axes_list(arrayfun(@(h) ~isempty(h) && isgraphics(h),axes_list));
    if isempty(valid_axes)
        return;
    end
    y_min = inf;
    y_max = -inf;
    for i = 1:numel(valid_axes)
        yl = ylim(valid_axes(i));
        y_min = min(y_min,yl(1));
        y_max = max(y_max,yl(2));
    end
    if ~isfinite(y_min) || ~isfinite(y_max) || y_max <= y_min
        return;
    end
    y_range = y_max-y_min;
    padding = 0.08*y_range;
    shared_limits = [y_min-padding y_max+padding];
    for i = 1:numel(valid_axes)
        ylim(valid_axes(i),shared_limits);
    end
    linkaxes(valid_axes,'y');
end
function synchronize_combined_type_y_axes(ax1,ax2)
    if isempty(ax1) || isempty(ax2) || ~isgraphics(ax1) || ~isgraphics(ax2)
        return;
    end
    yl1 = ylim(ax1);
    yl2 = ylim(ax2);
    y_min = min([yl1(1) yl2(1)]);
    y_max = max([yl1(2) yl2(2)]);
    if ~isfinite(y_min) || ~isfinite(y_max) || y_max <= y_min
        return;
    end
    y_range = y_max-y_min;
    padding = 0.08*y_range;
    shared_limits = [y_min-padding y_max+padding];
    ylim(ax1,shared_limits);
    ylim(ax2,shared_limits);
    linkaxes([ax1 ax2],'y');
end
%==========================================================================
% ANNEX: AGE / DATE / TSERIES CORRESPONDENCE
% One shared figure for all combined metrics (not repeated on each plot).
%==========================================================================
function figHandle = make_combined_type_correspondence_appendix(type_data,legend_table)
    figHandle = [];
    if isempty(type_data)
        return;
    end

    % Align type order with the violin comparison: SHAM, then FCD.
    type_names = upper(strtrim(string({type_data.Name})));
    idx_sham = find(type_names == "SHAM");
    idx_fcd = find(type_names == "FCD");
    ordered_idx = [idx_sham(:).' idx_fcd(:).'];
    ordered_idx = [ordered_idx setdiff(1:numel(type_data),ordered_idx,'stable')];
    type_data = type_data(ordered_idx);
    nTypes = numel(type_data);

    row_template = struct('Label','','Color',[0.25 0.25 0.25], ...
        'IsAnimal',false);
    columns = cell(1,nTypes);
    max_rows = 0;
    any_data = false;

    for t = 1:nTypes
        records = type_data(t).Records;
        type_name = char(string(type_data(t).Name));
        rows = repmat(row_template,0,1);
        if ~isempty(records)
            keys = strings(numel(records),1);
            for r = 1:numel(records)
                keys(r) = string(records(r).Line) + " | " + string(records(r).Animal);
            end
            unique_keys = unique(keys,'stable');
            unique_keys(strlength(unique_keys)==0) = [];

            for k = 1:numel(unique_keys)
                recs = records(keys == unique_keys(k));
                ages = double([recs.AgeValue]);
                dates = string({recs.Date});
                recordings = string({recs.RecordingName});
                valid = isfinite(ages);
                if ~any(valid)
                    continue;
                end
                recs = recs(valid);
                ages = ages(valid);
                dates = dates(valid);
                recordings = recordings(valid);

                tbl = table((1:numel(ages)).',ages(:),dates(:),recordings(:), ...
                    'VariableNames',{'OriginalIndex','Age','Date','TSeries'});
                tbl = sortrows(tbl,{'Age','Date','TSeries'});
                first = recs(tbl.OriginalIndex(1));
                [display_name,animal_color] = get_legend_display_and_color( ...
                    legend_table,type_name,first.Line,first.Animal);
                if isempty(display_name)
                    display_name = char(string(first.Animal));
                end
                if numel(animal_color)~=3 || any(~isfinite(animal_color))
                    animal_color = [0.30 0.30 0.30];
                end
                % Animal header (same coloring as its individual trajectories).
                header = row_template;
                header.Label = char(string(display_name));
                header.Color = animal_color;
                header.IsAnimal = true;
                rows(end+1,1) = header; %#ok<AGROW>

                unique_entries = strings(0,1);
                for j = 1:height(tbl)
                    date_str = char(tbl.Date(j));
                    tseries_str = char(tbl.TSeries(j));
                    if isempty(date_str)
                        date_str = '?';
                    end
                    if isempty(tseries_str)
                        tseries_str = '?';
                    end
                    entry = string(sprintf('P%g   |   %s   |   %s', ...
                        tbl.Age(j),date_str,tseries_str));
                    if any(unique_entries == entry)
                        continue;
                    end
                    unique_entries(end+1,1) = entry; %#ok<AGROW>
                    detail = row_template;
                    detail.Label = char(entry);
                    rows(end+1,1) = detail; %#ok<AGROW>
                end
                rows(end+1,1) = row_template; %#ok<AGROW> % breathing room
                any_data = true;
            end
        end
        columns{t} = rows;
        max_rows = max(max_rows,numel(rows));
    end
    if ~any_data
        return;
    end

    % Dynamic height prevents cramped or clipped text for large cohorts.
    figure_width = max(2200,1500*nTypes);
    figure_height = max(1000,46*(max_rows+3));
    figHandle = figure('Color','w', ...
        'Name','Age / date / TSeries correspondence', ...
        'Units','pixels','Position',[35 35 figure_width figure_height]);
    annotation(figHandle,'textbox',[0.035 0.945 0.93 0.04], ...
        'String','Age / date / TSeries correspondence', ...
        'Interpreter','none','EdgeColor','none', ...
        'FontWeight','bold','FontSize',28);

    for t = 1:nTypes
        xpos = 0.035+(t-1)*0.93/nTypes;
        ax = axes(figHandle,'Units','normalized', ...
            'Position',[xpos 0.035 0.91/nTypes 0.865]);
        hold(ax,'on');
        set(ax,'Visible','off','XLim',[0 1], ...
            'YLim',[0 max_rows+2],'YDir','reverse');
        type_name = char(string(type_data(t).Name));
        color = get_type_overlap_color(type_name,t,nTypes);
        text(ax,0.01,0,type_name,'FontWeight','bold', ...
            'FontSize',24,'Color',color, ...
            'Interpreter','none','VerticalAlignment','top');
        rows = columns{t};
        for r = 1:numel(rows)
            if isempty(rows(r).Label)
                continue;
            end
            if rows(r).IsAnimal
                text(ax,0.01,r,rows(r).Label, ...
                    'Interpreter','none','FontSize',20, ...
                    'FontWeight','bold','Color',rows(r).Color, ...
                    'VerticalAlignment','middle');
            else
                text(ax,0.035,r,rows(r).Label, ...
                    'Interpreter','none','FontSize',16, ...
                    'Color',[0.25 0.25 0.25], ...
                    'VerticalAlignment','middle');
            end
        end
    end
end

function animals = collect_period_points_for_multi_type(records,field_name,legend_table,type_name,period_idx,threshold)
    template = struct( ...
        'Line','', ...
        'Animal','', ...
        'Label','', ...
        'Color',[0.5 0.5 0.5], ...
        'MeanValue',NaN, ...
        'RecordingValues',[], ...
        'SeizureValues',[]);
    animals = repmat(template,0,1);
    if isempty(records)
        return;
    end

    % Identite unique = ligne + numero animal, sans fusion entre lignees.
    keys = strings(numel(records),1);
    for r = 1:numel(records)
        if ~isfinite(records(r).AgeValue)
            continue;
        end
        age = double(records(r).AgeValue);
        if (period_idx == 1 && age >= threshold) || ...
           (period_idx == 2 && age < threshold)
            continue;
        end
        keys(r) = string(records(r).Line) + "|" + string(records(r).Animal);
    end
    unique_keys = unique(keys,'stable');
    unique_keys(strlength(unique_keys)==0) = [];

    for k = 1:numel(unique_keys)
        recs = records(keys == unique_keys(k));
        recording_values = zeros(0,1);
        seizure_values = zeros(0,1);
        for r = 1:numel(recs)
            v = flatten_metric_values(recs(r).(field_name));
            if isempty(v)
                continue;
            end
            v = v(isfinite(v));
            if isempty(v)
                continue;
            end
            recording_mean = mean(v,'omitnan');
            if isfield(recs,'HadSeizure') && logical(recs(r).HadSeizure)
                seizure_values(end+1,1) = recording_mean; %#ok<AGROW>
            else
                recording_values(end+1,1) = recording_mean; %#ok<AGROW>
            end
        end
        if isempty(recording_values) && isempty(seizure_values)
            continue;
        end

        one = template;
        one.Line = char(string(recs(1).Line));
        one.Animal = char(string(recs(1).Animal));
        [label,c] = get_legend_display_and_color(legend_table,type_name,one.Line,one.Animal);
        if isempty(label)
            label = one.Animal;
        end
        if numel(c) ~= 3 || any(~isfinite(c))
            c = [0.5 0.5 0.5];
        end
        one.Label = label;
        one.Color = double(c(:).');
        one.RecordingValues = recording_values;
        one.SeizureValues = seizure_values;
        if ~isempty(recording_values)
            % Chaque recording est d'abord resume, chaque animal compte ensuite une fois.
            one.MeanValue = mean(recording_values,'omitnan');
        end
        animals(end+1,1) = one; %#ok<AGROW>
    end
end

function draw_simple_violin(ax,x0,y,face_color)
    y = double(y(:));
    y = y(isfinite(y));
    if isempty(y)
        return;
    end
    face_color = max(0,min(1,double(face_color(:).')));
    outline_color = 0.70*face_color;
    % n=1/2: seulement les points et la mediane, pas de densite artificielle.
    if numel(y) >= 3 && max(y) > min(y)
        y_grid = linspace(min(y),max(y),180).';
        bandwidth = local_kde_bandwidth(y);
        density = gaussian_kde(y,y_grid,bandwidth);
        max_density = max(density);
        if isfinite(max_density) && max_density > 0
            width = 0.37*density/max_density;
            patch(ax,[x0-width; flipud(x0+width)], ...
                [y_grid; flipud(y_grid)],face_color, ...
                'FaceAlpha',0.38,'EdgeColor',outline_color, ...
                'LineWidth',1.1,'HandleVisibility','off');
        end
    end
    q1 = local_percentile(y,25);
    q3 = local_percentile(y,75);
    med = median(y,'omitnan');
    plot(ax,[x0 x0],[q1 q3],'-','Color',[0.20 0.20 0.20], ...
        'LineWidth',2.5,'HandleVisibility','off');
    plot(ax,[x0-0.18 x0+0.18],[med med],'k-', ...
        'LineWidth',2.4,'HandleVisibility','off');
end

function visible_values = plot_colored_period_points(ax,x0,animals)
    visible_values = zeros(0,1);
    for k = 1:numel(animals)
        p = animals(k);
        % Deterministic, animal-specific jitter; stable between periods.
        identity = [char(string(p.Line)) '|' char(string(p.Animal))];
        cc = double(identity);
        seed = sum(cc.*(1:numel(cc)));
        offset = 0.15*sin(seed*0.357);

        for r = 1:numel(p.RecordingValues)
            xx = x0+offset+0.04*sin(13*r+seed);
            yy = p.RecordingValues(r);
            plot(ax,xx,yy,'o','LineStyle','none','MarkerSize',5.6, ...
                'MarkerEdgeColor',lighten_color(p.Color,0.34), ...
                'MarkerFaceColor','w','LineWidth',1.1, ...
                'HandleVisibility','off');
        end
        visible_values = [visible_values; p.RecordingValues(:)]; %#ok<AGROW>

        if isfinite(p.MeanValue)
            plot(ax,x0+offset,p.MeanValue,'o', ...
                'MarkerSize',9,'MarkerEdgeColor',[1 1 1], ...
                'MarkerFaceColor',p.Color,'LineWidth',1, ...
                'HandleVisibility','off');
        end

        % Seizures remain visible but do not contribute to the violin.
        for r = 1:numel(p.SeizureValues)
            yy = p.SeizureValues(r);
            visible_values(end+1,1) = yy; %#ok<AGROW>
            plot(ax,x0+offset+0.05,yy,'*', ...
                'Color',[0.90 0.00 0.00],'MarkerSize',12, ...
                'LineWidth',1.7,'LineStyle','none', ...
                'HandleVisibility','off');
        end
    end
end

function c = lighten_color(c,alpha)
    if nargin < 2 || isempty(alpha) || ~isfinite(alpha)
        alpha = 0.5;
    end
    c = double(c(:).');
    if numel(c) ~= 3 || any(~isfinite(c))
        c = [0.6 0.6 0.6];
    end
    c = max(0,min(1,(1-alpha)*c + alpha*[1 1 1]));
end

function plot_seizure_asterisks_offset(ax,x,y,reference_x)
    if nargin < 4 || isempty(reference_x)
        reference_x = x;
    end
    x = double(x(:));
    y = double(y(:));
    good = isfinite(x) & isfinite(y);
    if ~any(good)
        return;
    end
    x = x(good);
    y = y(good);
    x_offset = compute_seizure_marker_offset(reference_x);
    plot(ax,x+x_offset,y,'*', ...
        'Color',[0.90 0.00 0.00], ...
        'MarkerSize',11, ...
        'LineWidth',1.8, ...
        'HandleVisibility','off');
end
function x_offset = compute_seizure_marker_offset(x)
    x = double(x(:));
    x = x(isfinite(x));
    if isempty(x)
        x_offset = 0.8;
        return;
    end
    ux = unique(x,'sorted');
    if numel(ux) < 2
        x_offset = 0.8;
        return;
    end
    total_range = max(ux)-min(ux);
    x_offset = 0.012*total_range;
    x_offset = max(x_offset,0.65);
    x_offset = min(x_offset,1.20);
end
function plot_multi_type_individual_trajectories_with_legend_table(ax,type_data,def,legend_table)
    handles = gobjects(0,1);
    labels = cell(0,1);
    handle_types = cell(0,1);
    for t = 1:numel(type_data)
        current_type = char(string(type_data(t).Name));
        records = type_data(t).Records;
        ages = type_data(t).Ages;
        if isempty(records) || isempty(ages)
            continue;
        end
        animal_stats = collect_individual_animal_stats( ...
            records,ages,def.Field,current_type,'',legend_table,'type');
        for i = 1:numel(animal_stats)
            stats = animal_stats(i);
            x = double(ages(:));
            if isfield(stats,'means')
                y = double(stats.means(:));
            else
                y = double(stats.medians(:));
            end
            if isfield(stats,'sems')
                s = double(stats.sems(:));
            elseif isfield(stats,'stds')
                s = double(stats.stds(:));
            else
                s = nan(size(y));
            end
            good = isfinite(x) & isfinite(y);
            if ~any(good)
                continue;
            end
            xx = x(good);
            yy = y(good);
            ss = s(good);
            [xx,order_idx] = sort(xx);
            yy = yy(order_idx);
            ss = ss(order_idx);
            label = stats.legend_label;
            if isempty(label)
                label = stats.animal;
            end
            plot_pointwise_sem_errorbars(ax,xx,yy,ss,stats.color);
            h = plot(ax,xx,yy,'-o', ...
                'Color',stats.color, ...
                'MarkerEdgeColor',stats.color, ...
                'MarkerFaceColor','w', ...
                'LineWidth',1.6, ...
                'MarkerSize',5, ...
                'DisplayName',label);
            handles(end+1,1) = h; %#ok<AGROW>
            labels{end+1,1} = label; %#ok<AGROW>
            handle_types{end+1,1} = current_type; %#ok<AGROW>
            if isfield(stats,'seizure_ages') && isfield(stats,'seizure_means') && ...
                    ~isempty(stats.seizure_ages) && ~isempty(stats.seizure_means)
                nSeizure = min(numel(stats.seizure_ages),numel(stats.seizure_means));
                sx = double(stats.seizure_ages(1:nSeizure));
                sy = double(stats.seizure_means(1:nSeizure));
                validSeizure = isfinite(sx) & isfinite(sy);
                if any(validSeizure)
                    plot_seizure_asterisks_offset(ax,sx(validSeizure),sy(validSeizure),xx);
                end
            end
        end
    end
    if isempty(handles)
        text(ax,0.5,0.5,'No individual data', ...
            'Units','normalized', ...
            'HorizontalAlignment','center', ...
            'VerticalAlignment','middle');
        return;
    end
    unique_types = unique(handle_types,'stable');
    legend_handles = gobjects(0,1);
    legend_labels = cell(0,1);
    for t = 1:numel(unique_types)
        type_name = unique_types{t};
        type_idx = find(strcmp(handle_types,type_name));
        if isempty(type_idx)
            continue;
        end
        [~,local_unique] = unique(labels(type_idx),'stable');
        type_idx = type_idx(local_unique);
        type_color = get_type_overlap_color(type_name,t,numel(unique_types));
        h_header = plot(ax,nan,nan, ...
            'LineStyle','none', ...
            'Marker','none', ...
            'Color','none', ...
            'DisplayName',type_name);
        legend_handles(end+1,1) = h_header; %#ok<AGROW>
        legend_labels{end+1,1} = type_name; %#ok<AGROW>
        for j = 1:numel(type_idx)
            legend_handles(end+1,1) = handles(type_idx(j)); %#ok<AGROW>
            legend_labels{end+1,1} = labels{type_idx(j)}; %#ok<AGROW>
        end
    end
    legend(ax,legend_handles,legend_labels, ...
        'Location','eastoutside', ...
        'Interpreter','none','FontSize',16);
end
function has_data = plot_combined_type_individual_points_binned(ax,animal_stats,bin_starts,bin_centers,bin_width,type_color)
    has_data = false;
    if isempty(animal_stats) || isempty(bin_starts) || isempty(bin_centers)
        return;
    end
    light_color = 0.35*double(type_color(:).') + 0.65*[1 1 1];
    for i = 1:numel(animal_stats)
        stats = animal_stats(i);
        x = double(stats.ages(:));
        if isfield(stats,'means')
            y = double(stats.means(:));
        else
            y = double(stats.medians(:));
        end
        binned_y = nan(numel(bin_starts),1);
        for b = 1:numel(bin_starts)
            use = isfinite(x) & isfinite(y) & x >= bin_starts(b) & x < bin_starts(b)+bin_width;
            if any(use)
                binned_y(b) = mean(y(use),'omitnan');
            end
        end
        good = isfinite(binned_y);
        if any(good)
            xx = bin_centers(good);
            yy = binned_y(good);
            plot(ax,xx,yy,'-', ...
                'Color',light_color, ...
                'LineWidth',1.0, ...
                'HandleVisibility','off');
            has_data = true;
        end
        if isfield(stats,'seizure_ages') && isfield(stats,'seizure_means') && ...
                ~isempty(stats.seizure_ages) && ~isempty(stats.seizure_means)
            nSeizure = min(numel(stats.seizure_ages),numel(stats.seizure_means));
            seizure_age = double(stats.seizure_ages(1:nSeizure));
            sy = double(stats.seizure_means(1:nSeizure));
            sx = nan(size(seizure_age));
            for s = 1:numel(seizure_age)
                b = find(seizure_age(s) >= bin_starts & seizure_age(s) < bin_starts+bin_width,1,'first');
                if ~isempty(b)
                    sx(s) = bin_centers(b);
                end
            end
            validSeizure = isfinite(sx) & isfinite(sy);
            if any(validSeizure)
                plot_seizure_asterisks_offset(ax,sx(validSeizure),sy(validSeizure),bin_centers);
            end
        end
    end
end
function offsets = compute_combined_type_offsets(nPoints)
    if nargin < 1 || isempty(nPoints) || nPoints <= 0
        offsets = zeros(0,1);
        return;
    end
    if nPoints == 1
        offsets = 0;
        return;
    end
    offsets = linspace(-0.18,0.18,nPoints).';
end
function h = plot_combined_type_binned_moving_mean_with_sem(ax,animal_stats,bin_starts,bin_centers,bin_width,window_days,line_color,display_name)
    h = gobjects(0,1);
    if isempty(animal_stats) || isempty(bin_starts) || isempty(bin_centers)
        return;
    end
    if nargin < 6 || isempty(window_days) || ~isfinite(window_days) || window_days <= 0
        window_days = 30;
    end
    nBins = numel(bin_starts);
    binned_by_animal = nan(numel(animal_stats),nBins);
    for i = 1:numel(animal_stats)
        x = double(animal_stats(i).ages(:));
        if isfield(animal_stats(i),'fit_means')
            y = double(animal_stats(i).fit_means(:));
        elseif isfield(animal_stats(i),'means')
            y = double(animal_stats(i).means(:));
        else
            y = double(animal_stats(i).medians(:));
        end
        for b = 1:nBins
            use = isfinite(x) & isfinite(y) & x >= bin_starts(b) & x < bin_starts(b)+bin_width;
            if any(use)
                binned_by_animal(i,b) = mean(y(use),'omitnan');
            end
        end
    end
    group_mean = nan(nBins,1);
    group_sem = nan(nBins,1);
    n_animals_window = zeros(nBins,1);
    n_animals_exact_bin = sum(isfinite(binned_by_animal),1).';
    % Ne jamais extrapoler la moyenne lissee avant le premier bin ni apres
    % le dernier bin contenant une mesure reelle pour ce type.
    actual_bins = any(isfinite(binned_by_animal),1);
    actual_bin_idx = find(actual_bins);
    if isempty(actual_bin_idx)
        return;
    end
    first_observed_bin = actual_bin_idx(1);
    last_observed_bin = actual_bin_idx(end);
    half_window = window_days/2;
    for b = first_observed_bin:last_observed_bin
        smooth_bins = abs(bin_centers-bin_centers(b)) <= half_window;
        per_animal = nan(numel(animal_stats),1);
        for i = 1:numel(animal_stats)
            values = binned_by_animal(i,smooth_bins);
            values = values(isfinite(values));
            if ~isempty(values)
                per_animal(i) = mean(values,'omitnan');
            end
        end
        per_animal = per_animal(isfinite(per_animal));
        n_animals_window(b) = numel(per_animal);
        if n_animals_window(b) >= 2
            group_mean(b) = mean(per_animal,'omitnan');
        end
        exact_bin_values = binned_by_animal(:,b);
        exact_bin_values = exact_bin_values(isfinite(exact_bin_values));
        n_exact = numel(exact_bin_values);
        if n_exact >= 2
            group_sem(b) = std(exact_bin_values,0,'omitnan')/sqrt(n_exact);
        elseif n_exact == 1
            group_sem(b) = 0;
        end
    end
    good = isfinite(bin_centers) & isfinite(group_mean) & (n_animals_exact_bin > 0);
    if ~any(good)
        return;
    end
    xx = bin_centers(good);
    yy = group_mean(good);
    sem = group_sem(good);
    nn = n_animals_exact_bin(good);
    % Le n et le SEM affiches correspondent uniquement aux animaux mesures dans le bin de 5 jours courant.
    % Les bins sans animal mesure (n = 0) sont sautes : pas de point et pas de label.
    sem(~isfinite(sem)) = 0;
    plot_pointwise_sem_errorbars(ax,xx,yy,sem,line_color);
    h = plot(ax,xx,yy,'-', ...
        'Color',line_color, ...
        'LineWidth',3.0, ...
        'DisplayName',display_name);
    current_ylim = ylim(ax);
    y_span = max(current_ylim(2)-current_ylim(1),eps);
    is_sham = strcmpi(strtrim(char(string(display_name))),'SHAM');
    for k = 1:numel(xx)
        if is_sham
            n_y = yy(k)-sem(k)-0.018*y_span;
            vertical_alignment = 'top';
        else
            n_y = yy(k)+sem(k)+0.018*y_span;
            vertical_alignment = 'bottom';
        end
        text(ax,xx(k),n_y, ...
            sprintf('n=%d',nn(k)), ...
            'Color',line_color, ...
            'HorizontalAlignment','center', ...
            'VerticalAlignment',vertical_alignment, ...
            'FontSize',8, ...
            'FontWeight','bold', ...
            'Clipping','off', ...
            'HandleVisibility','off');
    end
end
function [bin_starts,bin_centers] = build_five_day_age_bins(ages)
    ages = double(ages(:));
    ages = ages(isfinite(ages));
    if isempty(ages)
        bin_starts = zeros(0,1);
        bin_centers = zeros(0,1);
        return;
    end
    first_bin = 5*floor(min(ages)/5);
    last_bin = 5*floor(max(ages)/5);
    bin_starts = (first_bin:5:last_bin).';
    bin_centers = bin_starts;
end
function widths = compute_pointwise_errorbar_widths(x)
    x = double(x(:));
    widths = zeros(size(x));
    if isempty(x)
        return;
    end
    if numel(x) == 1
        widths(:) = 0.35;
        return;
    end
    dx = diff(x);
    positive_dx = dx(dx > 0 & isfinite(dx));
    if isempty(positive_dx)
        default_width = 0.35;
    else
        default_width = 0.22*min(positive_dx);
    end
    default_width = max(default_width,0.12);
    for k = 1:numel(x)
        if k == 1
            local_dx = x(2) - x(1);
        elseif k == numel(x)
            local_dx = x(end) - x(end-1);
        else
            local_dx = min(x(k) - x(k-1),x(k+1) - x(k));
        end
        if ~isfinite(local_dx) || local_dx <= 0
            widths(k) = default_width;
        else
            widths(k) = max(0.22*local_dx,0.12);
        end
    end
end
function plot_pointwise_sem_errorbars(ax,x,y,s,line_color)
    if isempty(x) || isempty(y) || isempty(s)
        return;
    end
    x = double(x(:));
    y = double(y(:));
    s = double(s(:));
    widths = compute_pointwise_errorbar_widths(x);
    bar_color = 0.45*double(line_color(:).') + 0.55*[1 1 1];
    for k = 1:numel(x)
        if ~isfinite(x(k)) || ~isfinite(y(k)) || ~isfinite(s(k)) || s(k) <= 0
            continue;
        end
        cap_half_width = 0.75*widths(k);
        plot(ax,[x(k) x(k)],[y(k)-s(k) y(k)+s(k)],'-', ...
            'Color',bar_color, ...
            'LineWidth',1.4, ...
            'HandleVisibility','off');
        plot(ax,[x(k)-cap_half_width x(k)+cap_half_width],[y(k)-s(k) y(k)-s(k)],'-', ...
            'Color',bar_color, ...
            'LineWidth',1.4, ...
            'HandleVisibility','off');
        plot(ax,[x(k)-cap_half_width x(k)+cap_half_width],[y(k)+s(k) y(k)+s(k)],'-', ...
            'Color',bar_color, ...
            'LineWidth',1.4, ...
            'HandleVisibility','off');
    end
end
function format_age_axis_five_day_bins(ax,ages)
    [bin_starts,bin_centers] = build_five_day_age_bins(ages);
    if isempty(bin_starts)
        return;
    end
    labels = cell(numel(bin_starts),1);
    for k = 1:numel(bin_starts)
        labels{k} = sprintf('P%g-%g',bin_starts(k),bin_starts(k)+4);
    end
    if numel(bin_centers) == 1
        xlim(ax,[bin_centers(1)-2.5 bin_centers(1)+2.5]);
    else
        xlim(ax,[bin_starts(1)-2.5 bin_starts(end)+2.5]);
    end
    set(ax,'XTick',bin_centers, ...
        'XTickLabel',labels, ...
        'TickDir','out', ...
        'FontSize',8, ...
        'TickLabelInterpreter','none');
    xtickangle(ax,60);
    box(ax,'off');
end
function format_age_axis_no_labels(ax,ages)
    if isempty(ages)
        return;
    end
    ages = unique(ages(isfinite(ages)),'sorted');
    ages = ages(:)';
    if isempty(ages)
        return;
    end
    if numel(ages) == 1
        x_limits = [ages(1)-1 ages(1)+1];
    else
        total_age_range = max(ages)-min(ages);
        padding = max(1,0.03*total_age_range);
        x_limits = [min(ages)-padding max(ages)+padding];
    end
    xlim(ax,x_limits);
    set(ax,'XTick',ages,'XTickLabel',[],'TickDir','out','FontSize',8);
    box(ax,'off');
end
function format_individual_age_axis_common(ax,all_ages)
    ages = double(all_ages(:));
    ages = ages(isfinite(ages));
    if isempty(ages)
        return;
    end
    first_tick = 5*floor(min(ages)/5);
    last_tick = 5*ceil(max(ages)/5);
    ticks = first_tick:5:last_tick;
    if isempty(ticks)
        ticks = unique(ages,'sorted').';
    end
    labels = cell(numel(ticks),1);
    for k = 1:numel(ticks)
        labels{k} = sprintf('P%g',ticks(k));
    end
    if numel(ticks) == 1
        xlim(ax,[ticks(1)-2.5 ticks(1)+2.5]);
    else
        xlim(ax,[first_tick-2.5 last_tick+2.5]);
    end
    set(ax,'XTick',ticks, ...
        'XTickLabel',labels, ...
        'TickDir','out', ...
        'FontSize',11, ...
        'TickLabelInterpreter','none');
    xtickangle(ax,60);
    box(ax,'off');
end
function format_age_axis_staircase(ax,ages)
    if isempty(ages)
        return;
    end
    ages = unique(ages(isfinite(ages)),'sorted');
    ages = ages(:)';
    if isempty(ages)
        return;
    end
    if numel(ages) == 1
        x_limits = [ages(1)-1 ages(1)+1];
    else
        total_age_range = max(ages)-min(ages);
        padding = max(1,0.03*total_age_range);
        x_limits = [min(ages)-padding max(ages)+padding];
    end
    xlim(ax,x_limits);
    labels = cellstr(compose('P%g',ages));
    set(ax,'XTick',ages, ...
        'XTickLabel',labels, ...
        'TickDir','out', ...
        'FontSize',8, ...
        'TickLabelInterpreter','none');
    xtickangle(ax,60);
    box(ax,'off');
end
function combined_folder = get_combined_type_output_folder(output_folders_type)
    combined_folder = '';
    if nargin < 1 || isempty(output_folders_type)
        combined_folder = fullfile(pwd,'combined_types');
        return;
    end
    valid = false(numel(output_folders_type),1);
    for i = 1:numel(output_folders_type)
        valid(i) = ~isempty(output_folders_type{i});
    end
    folders = output_folders_type(valid);
    if isempty(folders)
        combined_folder = fullfile(pwd,'combined_types');
        return;
    end
    parents = cell(size(folders));
    for i = 1:numel(folders)
        parents{i} = fileparts(folders{i});
    end
    if all(strcmp(parents,parents{1}))
        base_folder = parents{1};
        if isempty(base_folder)
            base_folder = folders{1};
        end
    else
        base_folder = folders{1};
    end
    combined_folder = fullfile(base_folder,'combined_types');
end
function color = get_type_overlap_color(type_name,idx,nTypes)
    type_upper = upper(strtrim(char(string(type_name))));
    switch type_upper
        case 'FCD'
            color = [0.85 0.15 0.15];
        case 'SHAM'
            color = [0.20 0.60 0.25];
        case 'WT'
            color = [0.20 0.45 0.75];
        otherwise
            fallback = lines(max(nTypes,3));
            color = fallback(min(idx,size(fallback,1)),:);
    end
end
function delete_legacy_multi_type_metric_figures(folder_path)
    if isempty(folder_path) || exist(folder_path,'dir') ~= 7
        return;
    end
    patterns = { ...
        'multi_type_*_type_figures_and_overlap.png', ...
        'multi_type_*_combined_trajectories.png', ...
        'multi_type_*_before_after_P60_violin.png', ...
        'multi_type_*_before_after_P60_violin_per_animal.png'};
    for i = 1:numel(patterns)
        files = dir(fullfile(folder_path,patterns{i}));
        for k = 1:numel(files)
            if files(k).isdir
                continue;
            end
            file_path = fullfile(files(k).folder,files(k).name);
            try
                delete(file_path);
                fprintf('Old combined-type figure removed: %s\n',file_path);
            catch ME
                warning('Impossible de supprimer %s : %s',file_path,ME.message);
            end
        end
    end
end
%==========================================================================
% CORRELATIONS MOTION / ETAT SOUTENU / SCE
%==========================================================================
function figHandle = make_motion_correlation_figure(records,order_mode,current_type,current_line,legend_table)
    figHandle = [];
    [x_state,y_state,seizure_state,colors_state,labels_state] = ...
        collect_recording_correlation_points( ...
            records,'MeanSustainedTimeFraction',legend_table,current_type,current_line);
    [x_sce,y_sce,seizure_sce,colors_sce,labels_sce] = ...
        collect_recording_correlation_points( ...
            records,'SCENumber',legend_table,current_type,current_line);
    if isempty(x_state) && isempty(x_sce)
        return;
    end
    figHandle = figure('Color','w', ...
        'Name',sprintf('%s_MotionCorrelations_%s',current_type,order_mode), ...
        'Units','pixels','Position',[30 60 1650 760]);
    tl = tiledlayout(figHandle,1,2,'TileSpacing','compact','Padding','compact');
    if strcmpi(order_mode,'line') && ~isempty(current_line)
        title(tl,sprintf('%s | %s | Motion correlations',current_type,current_line), ...
            'Interpreter','none','FontWeight','bold','FontSize',16);
    else
        title(tl,sprintf('%s | Motion correlations',current_type), ...
            'Interpreter','none','FontWeight','bold','FontSize',16);
    end
    ax1 = nexttile(tl,1);
    hold(ax1,'on');
    plot_motion_correlation_panel( ...
        ax1,x_state,y_state,seizure_state,colors_state,labels_state, ...
        'Mean sustained-state time fraction', ...
        'Median motion modulation index', ...
        'Sustained state vs motion modulation');
    ax2 = nexttile(tl,2);
    hold(ax2,'on');
    plot_motion_correlation_panel( ...
        ax2,x_sce,y_sce,seizure_sce,colors_sce,labels_sce, ...
        'Median number of SCEs across planes', ...
        'Median motion modulation index', ...
        'SCE count vs motion modulation');
end
function [x,y,seizure,colors,labels] = collect_recording_correlation_points( ...
        records,x_field,legend_table,current_type,current_line)
    x = zeros(0,1);
    y = zeros(0,1);
    seizure = false(0,1);
    colors = zeros(0,3);
    labels = strings(0,1);
    if isempty(records)
        return;
    end
    for r = 1:numel(records)
        if ~isfield(records(r),x_field) || ...
                ~isfield(records(r),'MotionModulationIndex')
            continue;
        end
        xv = flatten_metric_values(records(r).(x_field));
        yv = flatten_metric_values(records(r).MotionModulationIndex);
        xv = xv(isfinite(xv));
        yv = yv(isfinite(yv));
        if isempty(xv) || isempty(yv)
            continue;
        end
        line_name = '';
        if isfield(records(r),'Line') && ~isempty(records(r).Line)
            line_name = char(string(records(r).Line));
        elseif ~isempty(current_line)
            line_name = char(string(current_line));
        end
        animal_name = char(string(records(r).Animal));
        [display_label,c] = get_legend_display_and_color( ...
            legend_table,current_type,line_name,animal_name);
        if isempty(display_label)
            display_label = animal_name;
        end
        if numel(c) ~= 3 || any(~isfinite(c))
            c = [0.45 0.45 0.45];
        end
        x(end+1,1) = median(xv,'omitnan'); %#ok<AGROW>
        y(end+1,1) = median(yv,'omitnan'); %#ok<AGROW>
        if isfield(records(r),'HadSeizure')
            seizure(end+1,1) = logical(records(r).HadSeizure); %#ok<AGROW>
        else
            seizure(end+1,1) = false; %#ok<AGROW>
        end
        colors(end+1,:) = double(c(:).'); %#ok<AGROW>
        labels(end+1,1) = string(display_label); %#ok<AGROW>
    end
    good = isfinite(x) & isfinite(y);
    x = x(good);
    y = y(good);
    seizure = seizure(good);
    colors = colors(good,:);
    labels = labels(good);
end
function plot_motion_correlation_panel( ...
        ax,x,y,seizure,colors,labels,x_label,y_label,panel_title)
    if isempty(x) || isempty(y)
        text(ax,0.5,0.5,'No data','Units','normalized', ...
            'HorizontalAlignment','center','VerticalAlignment','middle');
        xlabel(ax,x_label,'Interpreter','none');
        ylabel(ax,y_label,'Interpreter','none');
        title(ax,panel_title,'Interpreter','none','FontWeight','bold');
        grid(ax,'off');
        box(ax,'off');
        return;
    end
    handles = gobjects(0,1);
    legend_labels = cell(0,1);
    unique_labels = unique(labels,'stable');
    for i = 1:numel(unique_labels)
        idx = labels == unique_labels(i);
        if ~any(idx)
            continue;
        end
        first_idx = find(idx,1,'first');
        c = colors(first_idx,:);
        h = plot(ax,x(idx),y(idx),'o', ...
            'LineStyle','none', ...
            'MarkerSize',6, ...
            'MarkerEdgeColor',c, ...
            'MarkerFaceColor',c, ...
            'DisplayName',char(unique_labels(i)));
        handles(end+1,1) = h; %#ok<AGROW>
        legend_labels{end+1,1} = char(unique_labels(i)); %#ok<AGROW>
    end
    if any(seizure)
        plot(ax,x(seizure),y(seizure),'*', ...
            'LineStyle','none', ...
            'Color',[0.90 0.00 0.00], ...
            'MarkerSize',12, ...
            'LineWidth',1.8, ...
            'HandleVisibility','off');
        h_seizure = plot(ax,nan,nan,'*', ...
            'LineStyle','none', ...
            'Color',[0.90 0.00 0.00], ...
            'MarkerSize',10, ...
            'LineWidth',1.8, ...
            'DisplayName','Seizure recording');
        handles(end+1,1) = h_seizure; %#ok<AGROW>
        legend_labels{end+1,1} = 'Seizure recording'; %#ok<AGROW>
    end
    fit_mask = ~seizure & isfinite(x) & isfinite(y);
    [r_value,p_value,n_fit] = plot_black_linear_fit(ax,x(fit_mask),y(fit_mask));
    xlabel(ax,x_label,'Interpreter','none','FontWeight','bold');
    ylabel(ax,y_label,'Interpreter','none','FontWeight','bold');
    if isfinite(r_value)
        title(ax,sprintf('%s | r = %.2f, p = %.3g, n = %d', ...
            panel_title,r_value,p_value,n_fit), ...
            'Interpreter','none','FontWeight','bold');
    else
        title(ax,sprintf('%s | n = %d',panel_title,n_fit), ...
            'Interpreter','none','FontWeight','bold');
    end
    if any(seizure)
        text(ax,0.02,0.98,'Seizure recordings excluded from fit', ...
            'Units','normalized','VerticalAlignment','top', ...
            'Color',[0.75 0.00 0.00],'FontSize',8,'Interpreter','none');
    end
    if ~isempty(handles)
        [~,ia] = unique(legend_labels,'stable');
        legend(ax,handles(ia),legend_labels(ia), ...
            'Location','best','Interpreter','none');
    end
    grid(ax,'off');
    box(ax,'off');
end
function [r_value,p_value,n_fit] = plot_black_linear_fit(ax,x,y)
    r_value = NaN;
    p_value = NaN;
    x = double(x(:));
    y = double(y(:));
    good = isfinite(x) & isfinite(y);
    x = x(good);
    y = y(good);
    n_fit = numel(x);
    if n_fit < 2 || numel(unique(x)) < 2 || numel(unique(y)) < 2
        return;
    end
    C = corrcoef(x,y);
    if size(C,1) >= 2
        r_value = C(1,2);
    end
    try
        [~,P] = corrcoef(x,y);
        if size(P,1) >= 2
            p_value = P(1,2);
        end
    catch
        p_value = NaN;
    end
    coeff = polyfit(x,y,1);
    xx = linspace(min(x),max(x),100);
    yy = polyval(coeff,xx);
    plot(ax,xx,yy,'k-','LineWidth',1.8,'HandleVisibility','off');
end
%==========================================================================
% FIGURE UNE METRIQUE
%==========================================================================
function figHandle = make_metric_figure(records, ages, def, order_mode, ...
        current_type, current_line, current_animal, legend_table)
    if isempty(records) || isempty(ages)
        figHandle = [];
        return;
    end
    [by_age,~,~,~] = collect_metric_by_age(records,ages,def.Field);
    if ~has_any_metric_values(by_age)
        figHandle = [];
        return;
    end
    if strcmpi(order_mode,'animal')
        nCols = 1;
        width_px = 1000;
    else
        nCols = 2;
        width_px = 1650;
    end
    figHandle = figure('Color','w', ...
        'Name', sprintf('%s_%s_%s', current_type, def.Field, order_mode), ...
        'Units','pixels', 'Position',[30 60 width_px 760]);
    tl = tiledlayout(figHandle,1,nCols,'TileSpacing','compact','Padding','compact');
    title(tl, build_metric_figure_title(current_type, current_line, current_animal, def.Name, order_mode), ...
        'Interpreter','none', 'FontWeight','bold', 'FontSize',16);
    %--------------------------------------------------------------%
    % 1) VIOLINS : TOUS LES AGES REELS, TOUTES LES VALEURS/CELLULES
    %--------------------------------------------------------------%
    ax1 = nexttile(tl,1);
    hold(ax1,'on');
    violin_colors = get_violin_colors_by_age(records,ages,legend_table,current_type,current_line);
    plot_violin_by_age(ax1,ages,by_age,violin_colors);
    plot_seizure_metric_markers(ax1,records,def.Field);
    format_custom_age_axis(ax1,ages(:),cellstr(compose('P%g',ages(:))));
    title(ax1,'Distribution de toutes les valeurs par age','FontWeight','bold');
    ylabel(ax1,def.Unit,'Interpreter','none','FontWeight','bold');
    xlabel(ax1,'Age');
    grid(ax1,'off');
    %--------------------------------------------------------------%
    % 2) TRAJECTOIRES INDIVIDUELLES + MOYENNE GLISSANTE 15 JOURS
    %--------------------------------------------------------------%
    if nCols == 2
        ax2 = nexttile(tl,2);
        hold(ax2,'on');
        animal_stats = collect_individual_animal_stats(records,ages,def.Field, ...
            current_type,current_line,legend_table,order_mode);
        plot_individual_animal_medians(ax2,animal_stats,ages,order_mode);
        plot_population_moving_average(ax2,animal_stats,15);
        format_age_axis(ax2,ages);
        ylabel(ax2,def.Unit,'Interpreter','none','FontWeight','bold');
        xlabel(ax2,'Age');
        if strcmpi(order_mode,'line')
            title(ax2,'Trajectoires par animal (moyenne) +/- SEM + moyenne glissante 15 jours', ...
                'FontWeight','bold');
        else
            title(ax2,'Trajectoires par animal (moyenne) + moyenne glissante 15 jours', ...
                'FontWeight','bold');
        end
        grid(ax2,'off');
    end
end
function title_str = build_metric_figure_title(current_type, current_line, current_animal, metric_name, order_mode)
    switch lower(order_mode)
        case 'type'
            title_str = sprintf('%s | %s | by type', current_type, metric_name);
        case 'line'
            title_str = sprintf('%s | %s | %s | by line', current_type, current_line, metric_name);
        case 'animal'
            title_str = sprintf('%s | %s | %s | %s | by animal', ...
                current_type, current_line, current_animal, metric_name);
        otherwise
            title_str = sprintf('%s | %s', current_type, metric_name);
    end
end
%==========================================================================
% COLLECTE DES RECORDS GCaMP
%==========================================================================
function records = collect_basic_metric_records(animals)
    template = struct( ...
        'Type', '', ...
        'Line', '', ...
        'Animal', '', ...
        'Date', '', ...
        'RecordingName', '', ...
        'HadSeizure', false, ...
        'AgeRaw', [], ...
        'AgeValue', NaN, ...
        'Frequency', [], ...
        'Correlation', [], ...
        'Coupling', [], ...
        'MeanSustainedTimeFraction', [], ...
        'MeanSustainedTimePercent', [], ...
        'SustainedDuringMotionPct', [], ...
        'SustainedOutsideMotionPct', [], ...
        'SCEFrequency', [], ...
        'SCEParticipationFrequency', [], ...
        'SCENumber', [], ...
        'MotionModulationIndex', [], ...
        'MotionModulatedFraction', []);
    records = repmat(template,0,1);
    for k = 1:numel(animals)
        animal_struct = animals(k);
        if ~isfield(animal_struct,'results_analysis') || ...
                isempty(animal_struct.results_analysis) || ...
                ~isstruct(animal_struct.results_analysis)
            continue;
        end
        if ~isfield(animal_struct,'ages') || isempty(animal_struct.ages)
            continue;
        end
        if ~isfield(animal_struct,'dates') || isempty(animal_struct.dates)
            continue;
        end
        current_results = animal_struct.results_analysis;
        current_ages = normalize_record_cell(animal_struct.ages, inf);
        current_dates = normalize_record_cell(animal_struct.dates, inf);
        nRec_results = infer_nrec_from_current_results(current_results);
        nRec = max([numel(current_ages), numel(current_dates), nRec_results]);
        if nRec == 0
            continue;
        end
        current_ages = normalize_record_cell(current_ages, nRec);
        current_dates = normalize_record_cell(current_dates, nRec);
        animal_name = get_animal_name(animal_struct, k);
        line_name = '';
        if isfield(animal_struct,'line') && ~isempty(animal_struct.line)
            line_name = char(string(animal_struct.line));
        end
        type_name = '';
        if isfield(animal_struct,'type') && ~isempty(animal_struct.type)
            type_name = char(string(animal_struct.type));
        end
        for m = 1:nRec
            rec = template;
            rec.Type = type_name;
            rec.Line = line_name;
            rec.Animal = animal_name;
            rec.Date = value_to_text(get_record_value(current_dates,m));
            rec.RecordingName = get_recording_tseries_name(animal_struct,m);
            rec.HadSeizure = is_known_seizure_recording( ...
                rec.Line,rec.Animal,rec.Date,rec.RecordingName);
            rec.AgeRaw = get_record_value(current_ages,m);
            rec.AgeValue = parse_one_age(rec.AgeRaw);
            rec.Frequency = get_nested_record_value(current_results, ...
                {'gcamp_plane','activity','FrequencyPerCell'}, m, nRec);
            rec.Correlation = get_nested_record_value(current_results, ...
                {'gcamp_plane','correlations','max_corr_gcamp_gcamp_by_plane'}, m, nRec);
            rec.Coupling = get_nested_record_value(current_results, ...
                {'gcamp_plane','correlations','coupling_gcamp_gcamp_by_plane'}, m, nRec);
            rec.MeanSustainedTimeFraction = get_nested_record_value(current_results, ...
                {'gcamp_plane','activity','MeanSustainedTimeFraction'}, m, nRec);
            rec.MeanSustainedTimePercent = scale_metric_value(rec.MeanSustainedTimeFraction,100);
            rec.SustainedDuringMotionPct = get_nested_record_value(current_results, ...
                {'gcamp_plane','activity','SustainedTimePctDuringMotionByPlane'}, m, nRec);
            rec.SustainedOutsideMotionPct = get_nested_record_value(current_results, ...
                {'gcamp_plane','activity','SustainedTimePctOutsideMotionByPlane'}, m, nRec);
            rec.SCEFrequency = get_first_available_nested_record_value(current_results, ...
                {{'gcamp_plane','SCEs','FrequencyPerMinute'}, ...
                 {'gcamp_plane','SCEs','FrequencyPerMin'}, ...
                 {'gcamp_plane','SCEs','FrequencyByMinute'}, ...
                 {'gcamp_plane','SCEs','Frequency'}, ...
                 {'gcamp_plane','SCEs','FrequencyPerCell'}}, m, nRec);
            rec.SCEParticipationFrequency = get_nested_record_value(current_results, ...
                {'gcamp_plane','SCEs','FrequencyPerCell'}, m, nRec);
            rec.SCENumber = get_nested_record_value(current_results, ...
                {'gcamp_plane','SCEs','NumberByPlane'}, m, nRec);
            rec.MotionModulationIndex = get_nested_record_value(current_results, ...
                {'gcamp_plane','activity','MotionModulationIndex'}, m, nRec);
            rec.MotionModulatedFraction = get_nested_record_value(current_results, ...
                {'gcamp_plane','activity','MotionModulatedFraction'}, m, nRec);
            records(end+1,1) = rec; %#ok<AGROW>
        end
    end
end
%==========================================================================
% RECORDINGS AVEC CRISE EPILEPTIQUE
%==========================================================================
function recording_name = get_recording_tseries_name(animal_struct,m)
    recording_name = '';
    if ~isstruct(animal_struct) || ~isfield(animal_struct,'paths') || ...
            ~isstruct(animal_struct.paths)
        return;
    end
    candidate_fields = {'gcamp_root','gcamp_output','suite2p'};
    for i = 1:numel(candidate_fields)
        fn = candidate_fields{i};
        if ~isfield(animal_struct.paths,fn) || isempty(animal_struct.paths.(fn))
            continue;
        end
        current_path = get_record_value(animal_struct.paths.(fn),m);
        current_path = value_to_text(current_path);
        if isempty(current_path)
            continue;
        end
        token = regexp(current_path,'TSeries-[^\\\\/]+','match','once');
        if ~isempty(token)
            recording_name = token;
            return;
        end
    end
end
function tf = is_known_seizure_recording(line_name,animal_name,date_name,recording_name)
    tf = false;
    if isempty(recording_name)
        return;
    end
    catalog = seizure_recording_catalog();
    line_name = lower(strtrim(char(string(line_name))));
    animal_name = strtrim(char(string(animal_name)));
    recording_name = lower(strtrim(char(string(recording_name))));
    date_id = normalize_date_id(date_name);
    for i = 1:numel(catalog)
        same_line = strcmp(line_name,lower(catalog(i).Line));
        same_animal = strcmp(animal_name,catalog(i).Animal);
        same_recording = strcmp(recording_name,lower(catalog(i).TSeries));
        if ~(same_line && same_animal && same_recording)
            continue;
        end
        expected_date_id = normalize_date_id(catalog(i).Date);
        if isempty(date_id) || isempty(expected_date_id) || strcmp(date_id,expected_date_id)
            tf = true;
            return;
        end
    end
end
function catalog = seizure_recording_catalog()
    catalog = struct( ...
        'Line',{'mtor31','mtor46','mtor46'}, ...
        'Animal',{'1992','2469','2472'}, ...
        'Date',{'11/12/2025','03/06/2026','23/06/2026'}, ...
        'TSeries',{ ...
            'TSeries-12112025-1142-gcamp-001', ...
            'TSeries-06032026-1419-gcamp-001', ...
            'TSeries-06232026-0915-gcamp-001'});
end
function date_id = normalize_date_id(date_value)
    date_id = '';
    txt = value_to_text(date_value);
    if isempty(txt)
        return;
    end
    digits_only = regexprep(txt,'[^0-9]','');
    if numel(digits_only) >= 8
        date_id = digits_only(1:8);
    end
end
function plot_seizure_metric_markers(ax,records,field_name)
    if isempty(records) || ~isfield(records,'HadSeizure')
        return;
    end
    for r = 1:numel(records)
        if ~logical(records(r).HadSeizure) || ~isfinite(records(r).AgeValue)
            continue;
        end
        v = flatten_metric_values(records(r).(field_name));
        v = v(isfinite(v));
        if isempty(v)
            continue;
        end
        y = mean(v,'omitnan');
        if ~isfinite(y)
            continue;
        end
        plot_seizure_asterisks_offset(ax,records(r).AgeValue,y,[records.AgeValue]);
    end
end
%==========================================================================
% DEFINITIONS DES METRIQUES GCaMP
%==========================================================================
function defs = gcamp_metric_definitions()
    defs = struct( ...
        'Field', { ...
            'Frequency', ...
            'Correlation', ...
            'Coupling', ...
            'SCEFrequency', ...
            'MeanSustainedTimePercent', ...
            'MotionModulationIndex'}, ...
        'Name', { ...
            'Activity frequency', ...
            'Maximum pairwise Pearson correlation', ...
            'Coupling to population mean (max |r|, +/- 0.5 s)', ...
            'SCE frequency', ...
            'Mean % time in sustained state', ...
            'Motion modulation index'}, ...
        'Unit', { ...
            'events / min / cell', ...
            'Pearson r', ...
            'max |Pearson r|', ...
            'SCE / min', ...
            '%', ...
            '(f_active - f_inactive) / (f_active + f_inactive)'});
end
%==========================================================================
% PAR AGE
%==========================================================================
function [by_age, animals_by_age, medians, sems] = collect_metric_by_age(records, ages, field_name)
    nAges = numel(ages);
    by_age = cell(nAges,1);
    animals_by_age = cell(nAges,1);
    medians = nan(nAges,1);
    sems = nan(nAges,1);
    for a = 1:nAges
        age_mask = [records.AgeValue] == ages(a);
        age_records = records(age_mask);
        values = [];
        animal_list = strings(0,1);
        for r = 1:numel(age_records)
            v = flatten_metric_values(age_records(r).(field_name));
            if isempty(v)
                continue;
            end
            values = [values; v(:)]; %#ok<AGROW>
            animal_list(end+1,1) = string(age_records(r).Animal); %#ok<AGROW>
        end
        values = values(isfinite(values));
        by_age{a} = values;
        animals_by_age{a} = unique(animal_list,'stable');
        if ~isempty(values)
            medians(a) = median(values, 'omitnan');
            if numel(values) >= 2
                sems(a) = std(values,0,'omitnan')/sqrt(numel(values));
            else
                sems(a) = 0;
            end
        end
    end
end
%==========================================================================
% STATS PAR ANIMAL ET PAR AGE
%==========================================================================
function animal_stats = collect_individual_animal_stats(records, ages, field_name, ...
        current_type, current_line, legend_table, order_mode)
    animal_names = strings(numel(records),1);
    line_names = strings(numel(records),1);
    for i = 1:numel(records)
        animal_names(i) = string(records(i).Animal);
        if isfield(records(i),'Line') && ~isempty(records(i).Line)
            line_names(i) = string(records(i).Line);
        end
    end
    % Identifier un animal par sa lignee ET son numero. Sinon, au niveau
    % type, deux lignees ayant le meme numero d'animal sont fusionnees.
    animal_keys = line_names + " | " + animal_names;
    animal_keys(strlength(animal_names) == 0) = "";
    unique_keys = unique(animal_keys, 'stable');
    unique_keys(strlength(unique_keys) == 0) = [];
    animal_stats = repmat(struct( ...
        'animal','', ...
        'line','', ...
        'display_label','', ...
        'legend_label','', ...
        'color',[0.4 0.4 0.4], ...
        'ages',ages(:), ...
        'means',nan(numel(ages),1), ...
        'fit_means',nan(numel(ages),1), ...
        'medians',nan(numel(ages),1), ...
        'fit_medians',nan(numel(ages),1), ...
        'stds',nan(numel(ages),1), ...
        'sems',nan(numel(ages),1), ...
        'ns',zeros(numel(ages),1), ...
        'seizure_ages',zeros(0,1), ...
        'seizure_means',zeros(0,1), ...
        'seizure_medians',zeros(0,1)), numel(unique_keys),1);
    for i = 1:numel(unique_keys)
        idx_this = find(animal_keys == unique_keys(i));
        if isempty(idx_this)
            continue;
        end
        animal_name = char(animal_names(idx_this(1)));
        recs = records(idx_this);
        line_name = '';
        if ~isempty(recs(1).Line)
            line_name = recs(1).Line;
        elseif ~isempty(current_line)
            line_name = current_line;
        end
        [display_label, color] = get_legend_display_and_color( ...
            legend_table, current_type, line_name, animal_name);
        if isempty(display_label)
            display_label = animal_name;
        end
        if strcmpi(order_mode,'type')
            legend_label = sprintf('%s', display_label);
        else
            legend_label = display_label;
        end
        stats = animal_stats(i);
        stats.animal = animal_name;
        stats.line = line_name;
        stats.display_label = display_label;
        stats.legend_label = legend_label;
        stats.color = color;
        for a = 1:numel(ages)
            vals = [];
            fit_vals = [];
            for r = 1:numel(recs)
                if recs(r).AgeValue ~= ages(a)
                    continue;
                end
                v = flatten_metric_values(recs(r).(field_name));
                if isempty(v)
                    continue;
                end
                v = v(isfinite(v));
                if isempty(v)
                    continue;
                end
                vals = [vals; v(:)]; %#ok<AGROW>
                if isfield(recs(r),'HadSeizure') && logical(recs(r).HadSeizure)
                    stats.seizure_ages(end+1,1) = ages(a); %#ok<AGROW>
                    stats.seizure_means(end+1,1) = mean(v,'omitnan'); %#ok<AGROW>
                    stats.seizure_medians(end+1,1) = median(v,'omitnan'); %#ok<AGROW>
                else
                    fit_vals = [fit_vals; v(:)]; %#ok<AGROW>
                end
            end
            vals = vals(isfinite(vals));
            fit_vals = fit_vals(isfinite(fit_vals));
            if ~isempty(vals)
                stats.means(a) = mean(vals,'omitnan');
                stats.medians(a) = median(vals,'omitnan');
                stats.ns(a) = numel(vals);
                if numel(vals) >= 2
                    stats.stds(a) = std(vals,0,'omitnan');
                    stats.sems(a) = stats.stds(a)/sqrt(stats.ns(a));
                else
                    stats.stds(a) = 0;
                    stats.sems(a) = 0;
                end
            end
            if ~isempty(fit_vals)
                stats.fit_means(a) = mean(fit_vals,'omitnan');
                stats.fit_medians(a) = median(fit_vals,'omitnan');
            end
        end
        animal_stats(i) = stats;
    end
end
%==========================================================================
% TRACES DES MOYENNES INDIVIDUELLES + SEM
%==========================================================================
function tf = has_any_metric_values(by_age)
    tf = false;
    if isempty(by_age)
        return;
    end
    for i = 1:numel(by_age)
        v = by_age{i};
        if isnumeric(v) || islogical(v)
            v = double(v(:));
            if any(isfinite(v))
                tf = true;
                return;
            end
        end
    end
end
function colors = get_violin_colors_by_age(records,ages,legend_table,current_type,current_line)
    ages = double(ages(:));
    colors = nan(numel(ages),3);
    for a = 1:numel(ages)
        if ~isfinite(ages(a))
            continue;
        end
        idx_age = find([records.AgeValue] == ages(a));
        if isempty(idx_age)
            continue;
        end
        seen = strings(0,1);
        age_colors = zeros(0,3);
        for r = idx_age(:).'
            animal_name = char(string(records(r).Animal));
            line_name = '';
            if isfield(records(r),'Line') && ~isempty(records(r).Line)
                line_name = char(string(records(r).Line));
            elseif ~isempty(current_line)
                line_name = char(string(current_line));
            end
            key = string(line_name) + " | " + string(animal_name);
            if any(seen == key)
                continue;
            end
            seen(end+1,1) = key; %#ok<AGROW>
            [~,c] = get_legend_display_and_color(legend_table,current_type,line_name,animal_name);
            if numel(c) == 3 && all(isfinite(c))
                age_colors(end+1,:) = double(c(:).'); %#ok<AGROW>
            end
        end
        if ~isempty(age_colors)
            colors(a,:) = mean(age_colors,1,'omitnan');
        end
    end
    missing = ~all(isfinite(colors),2);
    colors(missing,:) = repmat([0.78 0.78 0.82],sum(missing),1);
end
function plot_violin_by_age(ax,ages,by_age,violin_colors)
    ages = double(ages(:));
    if isempty(ages) || isempty(by_age)
        return;
    end
    finite_ages = unique(ages(isfinite(ages)),'sorted');
    if numel(finite_ages) >= 2
        age_step = min(diff(finite_ages));
        half_width = max(0.12,0.34*age_step);
    else
        half_width = 0.34;
    end
    if nargin < 4 || isempty(violin_colors)
        violin_colors = repmat([0.78 0.78 0.82],numel(ages),1);
    end
    n = min(numel(ages),numel(by_age));
    for a = 1:n
        x0 = ages(a);
        if ~isfinite(x0)
            continue;
        end
        values = by_age{a};
        if isempty(values) || ~(isnumeric(values) || islogical(values))
            continue;
        end
        values = double(values(:));
        values = values(isfinite(values));
        if isempty(values)
            continue;
        end
        if size(violin_colors,1) >= a && size(violin_colors,2) == 3 && all(isfinite(violin_colors(a,:)))
            violin_face = max(0,min(1,double(violin_colors(a,:))));
        else
            violin_face = [0.78 0.78 0.82];
        end
        violin_edge = max(0,min(1,0.72*violin_face));
        med = median(values,'omitnan');
        q1 = local_percentile(values,25);
        q3 = local_percentile(values,75);
        if numel(values) >= 2 && max(values) > min(values)
            y_grid = linspace(min(values),max(values),160).';
            bandwidth = local_kde_bandwidth(values);
            density = gaussian_kde(values,y_grid,bandwidth);
            max_density = max(density);
            if isfinite(max_density) && max_density > 0
                width = half_width*(density/max_density);
                patch(ax,[x0-width; flipud(x0+width)], ...
                    [y_grid; flipud(y_grid)],violin_face, ...
                    'FaceAlpha',0.55,'EdgeColor',violin_edge, ...
                    'LineWidth',0.7,'HandleVisibility','off');
            end
        else
            plot(ax,[x0-half_width*0.35 x0+half_width*0.35],[med med],'-', ...
                'Color',violin_edge,'LineWidth',1.2,'HandleVisibility','off');
        end
        if isfinite(q1) && isfinite(q3)
            plot(ax,[x0 x0],[q1 q3],'k-','LineWidth',2.0,'HandleVisibility','off');
        end
        if isfinite(med)
            plot(ax,[x0-half_width*0.38 x0+half_width*0.38],[med med], ...
                'k-','LineWidth',2.4,'HandleVisibility','off');
        end
    end
end
function bandwidth = local_kde_bandwidth(values)
    values = double(values(:));
    values = values(isfinite(values));
    n = numel(values);
    if n <= 1
        bandwidth = 1;
        return;
    end
    sigma = std(values,0,'omitnan');
    q1 = local_percentile(values,25);
    q3 = local_percentile(values,75);
    robust_sigma = (q3-q1)/1.349;
    scale = min_positive([sigma robust_sigma]);
    if ~isfinite(scale) || scale <= 0
        scale = max(values)-min(values);
    end
    if ~isfinite(scale) || scale <= 0
        scale = max(abs(values));
    end
    if ~isfinite(scale) || scale <= 0
        scale = 1;
    end
    bandwidth = 0.9*scale*n^(-1/5);
    bandwidth = max(bandwidth,eps(scale));
end
function density = gaussian_kde(values,y_grid,bandwidth)
    values = double(values(:).');
    y_grid = double(y_grid(:));
    if isempty(values) || isempty(y_grid) || ~isfinite(bandwidth) || bandwidth <= 0
        density = zeros(size(y_grid));
        return;
    end
    z = (y_grid-values)/bandwidth;
    density = mean(exp(-0.5*z.^2),2)/(sqrt(2*pi)*bandwidth);
end
function value = local_percentile(values,pct)
    values = sort(double(values(:)));
    values = values(isfinite(values));
    if isempty(values)
        value = NaN;
        return;
    end
    if numel(values) == 1
        value = values(1);
        return;
    end
    pct = max(0,min(100,double(pct)));
    pos = 1+(numel(values)-1)*(pct/100);
    lo = floor(pos);
    hi = ceil(pos);
    if lo == hi
        value = values(lo);
    else
        alpha = pos-lo;
        value = values(lo)*(1-alpha)+values(hi)*alpha;
    end
end
function value = min_positive(values)
    values = double(values(:));
    values = values(isfinite(values) & values>0);
    if isempty(values)
        value = NaN;
    else
        value = min(values);
    end
end
function h = plot_population_moving_average(ax,animal_stats,window_days)
    h = gobjects(0,1);
    if nargin < 3 || isempty(window_days) || ~isfinite(window_days) || window_days <= 0
        window_days = 15;
    end
    all_ages = [];
    for i = 1:numel(animal_stats)
        x = double(animal_stats(i).ages(:));
        if isfield(animal_stats(i),'fit_means')
            y = double(animal_stats(i).fit_means(:));
        elseif isfield(animal_stats(i),'fit_medians')
            y = double(animal_stats(i).fit_medians(:));
        elseif isfield(animal_stats(i),'means')
            y = double(animal_stats(i).means(:));
        else
            y = double(animal_stats(i).medians(:));
        end
        good = isfinite(x) & isfinite(y);
        all_ages = [all_ages; x(good)]; %#ok<AGROW>
    end
    if isempty(all_ages)
        return;
    end
    x_grid = (floor(min(all_ages)):ceil(max(all_ages))).';
    half_window = window_days/2;
    moving_mean = nan(size(x_grid));
    for k = 1:numel(x_grid)
        per_animal = nan(numel(animal_stats),1);
        for i = 1:numel(animal_stats)
            x = double(animal_stats(i).ages(:));
            if isfield(animal_stats(i),'fit_medians')
                y = double(animal_stats(i).fit_medians(:));
            else
                y = double(animal_stats(i).medians(:));
            end
            use = isfinite(x) & isfinite(y) & abs(x-x_grid(k)) <= half_window;
            if any(use)
                per_animal(i) = mean(y(use),'omitnan');
            end
        end
        per_animal = per_animal(isfinite(per_animal));
        if ~isempty(per_animal)
            moving_mean(k) = mean(per_animal,'omitnan');
        end
    end
    good = isfinite(x_grid) & isfinite(moving_mean);
    if ~any(good)
        return;
    end
    h = plot(ax,x_grid(good),moving_mean(good),'k-', ...
        'LineWidth',1.5,'DisplayName','Moyenne glissante 15 jours', ...
        'HandleVisibility','off');
end
function plot_individual_animal_medians(ax, animal_stats, ages, order_mode)
    if nargin < 4
        order_mode = 'line';
    end
    handles = gobjects(0,1);
    labels = cell(0,1);
    band_alpha = 0.18;
    for i = 1:numel(animal_stats)
        stats = animal_stats(i);
        x = ages(:);
        if isfield(stats,'means')
            y = stats.means(:);
        else
            y = stats.medians(:);
        end
        if isfield(stats,'sems')
            s = stats.sems(:);
        else
            s = stats.stds(:);
        end
        % Conserver tous les ages mesures pour cet animal : un age
        % intermediaire absent ne doit pas couper sa trajectoire.
        good = isfinite(x) & isfinite(y);
        if ~any(good)
            continue;
        end
        xx = x(good);
        yy = y(good);
        ss = s(good);
        ss(~isfinite(ss)) = 0;
        ss = max(ss, 0);
        % SEM individuel UNIQUEMENT pour les figures par lignee.
        % La figure par type garde les courbes colorees sans bandeau.
        % Les bandeaux ne figurent jamais dans la legende originale.
        if strcmpi(order_mode, 'line')
            if numel(xx) >= 2
                patch(ax, [xx; flipud(xx)], ...
                    [yy + ss; flipud(yy - ss)], stats.color, ...
                    'FaceAlpha', band_alpha, ...
                    'EdgeColor', 'none', ...
                    'HandleVisibility', 'off');
            elseif ss > 0
                % Un seul age : bande verticale de largeur non nulle.
                finite_ages = ages(isfinite(ages));
                if numel(finite_ages) > 1
                    sorted_ages = unique(sort(finite_ages(:)));
                    dx = min(diff(sorted_ages)) * 0.12;
                else
                    dx = 0.18;
                end
                patch(ax, xx + [-dx; dx; dx; -dx], ...
                    yy + [-ss; -ss; ss; ss], stats.color, ...
                    'FaceAlpha', band_alpha, ...
                    'EdgeColor', 'none', ...
                    'HandleVisibility', 'off');
            end
        end
        % Une courbe par animal, y compris entre deux ages distants.
        h = plot(ax, xx, yy, '-o', ...
            'Color', stats.color, ...
            'MarkerEdgeColor', stats.color, ...
            'MarkerFaceColor', 'w', ...
            'LineWidth', 1.8, ...
            'MarkerSize', 6, ...
            'DisplayName', stats.legend_label);
        handles(end+1,1) = h; %#ok<AGROW>
        labels{end+1,1} = stats.legend_label; %#ok<AGROW>
        if isfield(stats,'seizure_ages') && isfield(stats,'seizure_means') && ...
                ~isempty(stats.seizure_ages) && ~isempty(stats.seizure_means)
            nSeizure = min(numel(stats.seizure_ages),numel(stats.seizure_means));
            sx = double(stats.seizure_ages(1:nSeizure));
            sy = double(stats.seizure_means(1:nSeizure));
            validSeizure = isfinite(sx) & isfinite(sy);
            if any(validSeizure)
                plot_seizure_asterisks_offset(ax,sx(validSeizure),sy(validSeizure));
            end
        end
    end
    if isempty(handles)
        text(ax,0.5,0.5,'No individual data', ...
            'Units','normalized', ...
            'HorizontalAlignment','center', ...
            'VerticalAlignment','middle');
        return;
    end
    [~, ia] = unique(labels, 'stable');
    handles = handles(ia);
    labels = labels(ia);
    if strcmpi(order_mode,'type')
        legend(ax, handles, labels, 'Location','eastoutside', 'Interpreter','none');
    else
        legend(ax, handles, labels, 'Location','best', 'Interpreter','none');
    end
end
%==========================================================================
% MEDIANE GLOBALE + BANDEAU SEM
%==========================================================================
function plot_median_with_std_band(ax, ages, medians, stds, line_color)
    x = ages(:);
    y = medians(:);
    s = stds(:);
    if nargin < 5 || isempty(line_color)
        line_color = [0 0 0];
    end
    good = isfinite(x) & isfinite(y);
    if ~any(good)
        text(ax,0.5,0.5,'No data', ...
            'Units','normalized', ...
            'HorizontalAlignment','center', ...
            'VerticalAlignment','middle');
        return;
    end
    s(~isfinite(s)) = 0;
    good_idx = find(good);
    run_breaks = [1; find(diff(good_idx) > 1) + 1; numel(good_idx) + 1];
    for r = 1:numel(run_breaks)-1
        idx = good_idx(run_breaks(r):run_breaks(r+1)-1);
        xx = x(idx);
        yy = y(idx);
        ss = s(idx);
        patch(ax, [xx; flipud(xx)], [yy+ss; flipud(yy-ss)], ...
            line_color, 'FaceAlpha',0.15, 'EdgeColor','none', ...
            'HandleVisibility','off');
        plot(ax, xx, yy, '-o', ...
            'Color', line_color, ...
            'MarkerEdgeColor', line_color, ...
            'MarkerFaceColor', 'w', ...
            'LineWidth', 2, ...
            'MarkerSize', 6);
    end
end
%==========================================================================
% FORMAT AXE AGE POUR LE POOLING
%==========================================================================
function format_custom_age_axis(ax, x_values, labels)
    if isempty(x_values)
        return;
    end
    x_values = x_values(:)';
    labels = labels(:)';
    good = isfinite(x_values);
    x_values = x_values(good);
    labels = labels(good);
    if isempty(x_values)
        return;
    end
    if numel(x_values) == 1
        xlim(ax, [x_values(1)-1, x_values(1)+1]);
    else
        total_range = max(x_values) - min(x_values);
        padding = max(1, 0.08 * total_range);
        xlim(ax, [min(x_values)-padding, max(x_values)+padding]);
    end
    set(ax, ...
        'XTick', x_values, ...
        'XTickLabel', labels, ...
        'TickDir', 'out', ...
        'FontSize', 8, ...
        'TickLabelInterpreter', 'none');
    xtickangle(ax, 45);
    box(ax, 'off');
end
%==========================================================================
% FORMAT AXE AGE
%==========================================================================
function format_age_axis(ax, ages)
    if isempty(ages)
        return;
    end
    ages = unique(ages(isfinite(ages)), 'sorted');
    ages = ages(:)';
    if isempty(ages)
        return;
    end
    if numel(ages) == 1
        xlim(ax, [ages(1)-1, ages(1)+1]);
    else
        total_age_range = max(ages) - min(ages);
        padding = max(1, 0.03 * total_age_range);
        xlim(ax, [min(ages)-padding, max(ages)+padding]);
    end
    % Afficher les ages reels (sans modifier la position des points).
    labels = cellstr(compose('P%g', ages));
    % Plus d'inclinaison et police reduite pour gagner de la place.
    % Si les ages sont vraiment trop serres, ne masquer que certains
    % TEXTES : toutes les graduations et toutes les mesures restent.
    set(ax, 'XTick', ages, 'TickDir', 'out', ...
        'FontSize', 8, 'TickLabelInterpreter', 'none');
    xtickangle(ax, 70);
    if numel(ages) > 2
        drawnow;  % dimensions reelles apres mise en page et legende
        ax_px = getpixelposition(ax, true);
        axis_limits = xlim(ax);
        axis_width = max(1, ax_px(3));
        x_px = (ages - axis_limits(1)) / diff(axis_limits) * axis_width;
        % Largeur de securite pour les textes inclines P7, P12, P100...
        % (on conserve en priorite les premiers/derniers ages).
        min_gap_px = 17;
        keep = false(size(ages));
        keep([1 end]) = true;
        last_kept = 1;
        for k = 2:numel(ages)-1
            if x_px(k) - x_px(last_kept) >= min_gap_px && ...
                    x_px(end) - x_px(k) >= min_gap_px
                keep(k) = true;
                last_kept = k;
            end
        end
        labels(~keep) = {''};
    end
    set(ax, 'XTickLabel', labels);
    box(ax, 'off');
end
%==========================================================================
% HELPERS DE LEGENDE
%==========================================================================
function [display_label, color] = get_legend_display_and_color(legend_table, type_name, line_name, animal_name)
    display_label = '';
    color = [0.45 0.45 0.45];
    if isempty(legend_table) || ~istable(legend_table)
        display_label = animal_name;
        return;
    end
    required_vars = {'Type','Line','Animal','DisplayAnimal','Red','Green','Blue'};
    if ~all(ismember(required_vars, legend_table.Properties.VariableNames))
        display_label = animal_name;
        return;
    end
    rows = string(legend_table.Type) == string(type_name) & ...
           string(legend_table.Line) == string(line_name) & ...
           string(legend_table.Animal) == string(animal_name);
    idx = find(rows, 1, 'first');
    if isempty(idx)
        % Fallback sans contrainte sur la ligne.
        rows = string(legend_table.Type) == string(type_name) & ...
               string(legend_table.Animal) == string(animal_name);
        idx = find(rows, 1, 'first');
    end
    if isempty(idx)
        display_label = animal_name;
        return;
    end
    display_label = char(string(legend_table.DisplayAnimal(idx)));
    color = [legend_table.Red(idx), legend_table.Green(idx), legend_table.Blue(idx)];
    if any(~isfinite(color))
        color = [0.45 0.45 0.45];
    end
end
function legend_table = initialize_empty_legend_table()
    legend_table = table( ...
        string.empty(0,1), ...
        string.empty(0,1), ...
        string.empty(0,1), ...
        string.empty(0,1), ...
        nan(0,1), nan(0,1), nan(0,1), ...
        'VariableNames', { ...
            'Type','Line','Animal','DisplayAnimal','Red','Green','Blue'});
end
%==========================================================================
% APLATIR UNE METRIQUE
%==========================================================================
function vals = flatten_metric_values(x)
    vals = [];
    if isempty(x)
        return;
    end
    if iscell(x)
        for i = 1:numel(x)
            current_vals = flatten_metric_values(x{i});
            if ~isempty(current_vals)
                vals = [vals; current_vals(:)]; %#ok<AGROW>
            end
        end
        return;
    end
    if isstruct(x)
        return;
    end
    if ~(isnumeric(x) || islogical(x))
        return;
    end
    x = double(x(:));
    vals = x(isfinite(x));
end
%==========================================================================
% GET NESTED RECORD VALUE
%==========================================================================
function value = get_nested_record_value(S, path_fields, idx, nRec)
    value = [];
    x = get_nested_field_or_empty(S, path_fields);
    if isempty(x)
        return;
    end
    if iscell(x)
        if isvector(x)
            if numel(x) >= idx
                value = x{idx};
            end
            return;
        end
        if size(x,1) == nRec && idx <= size(x,1)
            value = x(idx,:);
            return;
        end
        if numel(x) >= idx
            value = x{idx};
        end
        return;
    end
    if isstring(x)
        if numel(x) >= idx
            value = x(idx);
        elseif idx == 1
            value = x;
        end
        return;
    end
    if isnumeric(x) || islogical(x)
        if ~isvector(x) && size(x,1) == nRec && idx <= size(x,1)
            value = x(idx,:);
            return;
        end
        if isvector(x) && numel(x) == nRec
            value = x(idx);
            return;
        end
        if idx == 1
            value = x;
        end
        return;
    end
    if idx == 1
        value = x;
    end
end
function value = get_first_available_nested_record_value(S, path_list, idx, nRec)
    value = [];
    if isempty(path_list)
        return;
    end
    for i = 1:numel(path_list)
        value = get_nested_record_value(S, path_list{i}, idx, nRec);
        if ~isempty(value)
            return;
        end
    end
end
function value = scale_metric_value(x, scale_factor)
    value = x;
    if isempty(x)
        return;
    end
    if isnumeric(x) || islogical(x)
        value = double(x).*double(scale_factor);
    elseif iscell(x)
        value = cellfun(@(y) scale_metric_value(y,scale_factor), x, 'UniformOutput', false);
    end
end
%==========================================================================
% GET NESTED FIELD
%==========================================================================
function x = get_nested_field_or_empty(S, path_fields)
    x = [];
    current = S;
    for i = 1:numel(path_fields)
        fn = path_fields{i};
        if ~isstruct(current) || ~isfield(current, fn)
            return;
        end
        current = current.(fn);
    end
    x = current;
end
%==========================================================================
% NOMBRE DE RECORDINGS
%==========================================================================
function nRec = infer_nrec_from_current_results(results_analysis)
    nRec = 0;
    candidate_paths = { ...
        {'gcamp_plane','activity','FrequencyPerCell'}, ...
        {'gcamp_plane','correlations','max_corr_gcamp_gcamp_by_plane'}, ...
        {'gcamp_plane','correlations','coupling_gcamp_gcamp_by_plane'}, ...
        {'gcamp_plane','activity','MeanSustainedTimeFraction'}, ...
        {'gcamp_plane','activity','SustainedTimePctDuringMotionByPlane'}, ...
        {'gcamp_plane','activity','SustainedTimePctOutsideMotionByPlane'}, ...
        {'gcamp_plane','activity','MotionModulationIndex'}, ...
        {'gcamp_plane','activity','MotionModulatedFraction'}, ...
        {'gcamp_plane','SCEs','FrequencyPerMinute'}, ...
        {'gcamp_plane','SCEs','FrequencyPerMin'}, ...
        {'gcamp_plane','SCEs','FrequencyByMinute'}, ...
        {'gcamp_plane','SCEs','Frequency'}, ...
        {'gcamp_plane','SCEs','FrequencyPerCell'}, ...
        {'gcamp_plane','SCEs','NumberByPlane'} ...
    };
    for i = 1:numel(candidate_paths)
        x = get_nested_field_or_empty(results_analysis, candidate_paths{i});
        if isempty(x)
            continue;
        end
        if iscell(x) || isstring(x)
            if isvector(x)
                nRec = max(nRec, numel(x));
            else
                nRec = max(nRec, size(x,1));
            end
        elseif isnumeric(x) || islogical(x)
            if isvector(x)
                nRec = max(nRec, numel(x));
            else
                nRec = max(nRec, size(x,1));
            end
        end
    end
end
%==========================================================================
% NORMALISER RECORD CELL
%==========================================================================
function C = normalize_record_cell(C, nRec)
    if ~iscell(C)
        if isstring(C)
            C = cellstr(C(:));
        elseif isnumeric(C) || islogical(C)
            C = num2cell(C(:));
        elseif ischar(C)
            C = {C};
        else
            C = {C};
        end
    else
        C = C(:);
    end
    if isinf(nRec)
        return;
    end
    if numel(C) < nRec
        C(end+1:nRec,1) = {[]};
    elseif numel(C) > nRec
        C = C(1:nRec);
    end
end
%==========================================================================
% GET RECORD VALUE
%==========================================================================
function value = get_record_value(C, idx)
    value = [];
    if isempty(C) || idx > numel(C)
        return;
    end
    if iscell(C)
        value = C{idx};
    else
        value = C(idx);
    end
end
%==========================================================================
% PARSE AGE
%==========================================================================
function age_value = parse_one_age(age_raw)
    age_value = NaN;
    if isempty(age_raw)
        return;
    end
    if isnumeric(age_raw) || islogical(age_raw)
        age_raw = double(age_raw);
        if isscalar(age_raw) && isfinite(age_raw)
            age_value = age_raw;
        end
        return;
    end
    if iscell(age_raw)
        if ~isempty(age_raw)
            age_value = parse_one_age(age_raw{1});
        end
        return;
    end
    if isstring(age_raw) || ischar(age_raw)
        tok = regexp(char(age_raw), '\d+(\\\\.\d+)?', 'match', 'once');
        if ~isempty(tok)
            age_value = str2double(tok);
        end
    end
end
%==========================================================================
% VALUE TO TEXT
%==========================================================================
function txt = value_to_text(x)
    txt = '';
    if isempty(x)
        return;
    end
    if iscell(x)
        if ~isempty(x)
            txt = value_to_text(x{1});
        end
        return;
    end
    if isdatetime(x)
        txt = char(string(x));
        return;
    end
    if isstring(x)
        if ~isempty(x)
            txt = char(x(1));
        end
        return;
    end
    if ischar(x)
        txt = x;
        return;
    end
    if isnumeric(x) || islogical(x)
        if isscalar(x)
            txt = char(string(x));
        end
    end
end
%==========================================================================
% ANIMAL NAME
%==========================================================================
function animal_name = get_animal_name(animal_struct, fallback_idx)
    animal_name = sprintf('animal_%d', fallback_idx);
    candidate_fields = {'animal','animal_group','name'};
    for i = 1:numel(candidate_fields)
        fn = candidate_fields{i};
        if isfield(animal_struct, fn) && ~isempty(animal_struct.(fn))
            animal_name = char(string(animal_struct.(fn)));
            return;
        end
    end
end
%==========================================================================
% CLEAN NUMERIC
%==========================================================================
function x = clean_numeric(x)
    if isempty(x) || ~(isnumeric(x) || islogical(x))
        x = [];
        return;
    end
    x = double(x(:));
    x = x(isfinite(x));
end
%==========================================================================
% SANITIZE FILENAME
%==========================================================================
function safe_name = sanitize_filename_basic_metrics(input_name)
    safe_name = char(string(input_name));
    safe_name = regexprep(safe_name, '[<>:"/\\\\\\\\|?*]', '_');
    safe_name = strrep(safe_name, ' ', '_');
end
%==========================================================================
% SUPPRIMER LES ANCIENNES FIGURES DE STATES / PERIODES
%==========================================================================
function delete_legacy_state_figures(folder_path)
    if isempty(folder_path) || exist(folder_path,'dir') ~= 7
        return;
    end
    patterns = { ...
        '*StateOccupancy*.png', ...
        '*SustainedCellProportion*.png', ...
        '*MeanSustainedPeriodsPerCell*.png', ...
        '*MeanSustainedFrequency*.png', ...
        '*SilentCellProportion*.png', ...
        '*MeanSilentPeriodsPerCell*.png', ...
        '*MeanSilenceDuration*.png', ...
        '*MotionModulatedFraction*.png', ...
        '*SCEParticipationFrequency*.png'};
    for i = 1:numel(patterns)
        files = dir(fullfile(folder_path,patterns{i}));
        for k = 1:numel(files)
            if files(k).isdir
                continue;
            end
            file_path = fullfile(files(k).folder,files(k).name);
            try
                delete(file_path);
                fprintf('Legacy state figure removed: %s\n',file_path);
            catch ME
                warning('Impossible de supprimer %s : %s',file_path,ME.message);
            end
        end
    end
end
%==========================================================================
% SAVE FIGURE
%==========================================================================
function save_figure_png(figHandle, save_folder, filename)
    if isempty(figHandle) || ~ishghandle(figHandle)
        return;
    end
    if exist(save_folder,'dir') ~= 7
        mkdir(save_folder);
    end
    output_path = fullfile(save_folder, filename);
    % Conserver la taille de la figure, notamment pour les panneaux
    % verticaux de la synthese animale.
    drawnow;
    try
        exportgraphics(figHandle, output_path, 'Resolution', 300);
    catch
        saveas(figHandle, output_path);
    end
    fprintf('Figure saved: %s\n', output_path);
end
