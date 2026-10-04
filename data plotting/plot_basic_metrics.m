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
%   - Cells with >= 1 sustained-activity period
%   - Mean sustained periods per cell
%   - Mean sustained-state frequency
%   - Cells with >= 1 silent period
%   - Mean silent periods per cell
%   - Mean silence duration
%   - State occupancy: sustained / basal / silent time fractions
%   - SCE participation frequency per cell
%   - Motion modulation index
%   - Fraction of locomotion-modulated neurons (MMI > 0)
%
% IMPORTANT :
% - Les cellules electroporees / blue sont ignorees dans cette fonction.
% - include_electroporated est conserve uniquement pour compatibilite.
% - Aucune figure autonome par animal n'est generee.
% - Une figure deja presente sur disque n'est jamais recreee.
% - Les recordings avec crise epileptique sont marques par un asterisque rouge.
% - Ils restent visibles dans les distributions/trajectoires mais sont exclus
%   uniquement de la moyenne glissante populationnelle noire.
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
%   - ordre lignee : une figure par metrique, mediane globale + individuelles
%   - ordre type   : une figure par metrique, mediane globale + individuelles
%   - Le panneau gauche montre un violin plot pour chaque age reel.
%   - Le panneau droit montre les trajectoires individuelles et une
%     moyenne glissante populationnelle centree sur 15 jours.
% Aucune figure de distribution / violons n'est creee ici.
%
% Pour l'ordre lignee, les medianes individuelles sont colorees par animal,
% reliees entre tous leurs ages mesures (meme non contigus), avec une legende par animal.
% Leurs ecarts-types sont representes par des bandeaux semi-transparents.
%
% Pour l'ordre type : les medianes individuelles sans bandeau SD ;
% la legende d'origine affiche aussi la lignee.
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
                    filename = sprintf('%s_%s_type_medians_by_age.png', ...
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
                state_filename = sprintf('%s_StateOccupancy_type_medians_by_age.png', ...
                    sanitize_filename_basic_metrics(current_type));
                state_out_path = fullfile(type_folder,state_filename);
                type_key = matlab.lang.makeValidName(current_type);
                figs.(type_key).type.StateOccupancy = state_out_path;
                if exist(state_out_path,'file') ~= 2
                    stateFig = [];
                    try
                        stateFig = make_state_occupancy_figure( ...
                            type_records,type_ages,'type',current_type,'');
                        if ~isempty(stateFig)
                            save_figure_png(stateFig,type_folder,state_filename);
                        end
                    catch ME
                        warning('Type StateOccupancy %s: %s',current_type,ME.message);
                    end
                    if ~isempty(stateFig) && isgraphics(stateFig)
                        close(stateFig);
                    end
                else
                    fprintf('Figure already exists, skipped: %s\n',state_out_path);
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
                filename = sprintf('%s_%s_%s_line_medians_by_age.png', ...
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
            state_filename = sprintf('%s_%s_StateOccupancy_line_medians_by_age.png', ...
                sanitize_filename_basic_metrics(current_type), ...
                sanitize_filename_basic_metrics(current_line));
            state_out_path = fullfile(line_folder,state_filename);
            figs.(matlab.lang.makeValidName(current_type)).line.(line_key).StateOccupancy = state_out_path;
            if exist(state_out_path,'file') ~= 2
                stateFig = [];
                try
                    stateFig = make_state_occupancy_figure( ...
                        line_records,line_ages,'line',current_type,current_line);
                    if ~isempty(stateFig)
                        save_figure_png(stateFig,line_folder,state_filename);
                    end
                catch ME
                    warning('Line StateOccupancy %s | %s: %s', ...
                        current_type,current_line,ME.message);
                end
                if ~isempty(stateFig) && isgraphics(stateFig)
                    close(stateFig);
                end
            else
                fprintf('Figure already exists, skipped: %s\n',state_out_path);
            end
        end
    end
    if numel(combined_type_data) > 1
        combined_folder = get_combined_type_output_folder(output_folders_type);
        if exist(combined_folder,'dir') ~= 7
            mkdir(combined_folder);
        end
        for metric_idx = 1:numel(defs)
            def = defs(metric_idx);
            filename = sprintf('multi_type_%s_type_figures_and_overlap.png',def.Field);
            out_path = fullfile(combined_folder,filename);
            figs.multi_type.(def.Field) = out_path;
            if exist(out_path,'file') == 2
                fprintf('Figure already exists, skipped: %s\n',out_path);
                continue;
            end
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
        state_filename = 'multi_type_StateOccupancy_comparison.png';
        state_out_path = fullfile(combined_folder,state_filename);
        figs.multi_type.StateOccupancy = state_out_path;
        if exist(state_out_path,'file') ~= 2
            stateFig = [];
            try
                stateFig = make_multi_type_state_occupancy_figure(combined_type_data);
                if ~isempty(stateFig)
                    save_figure_png(stateFig,combined_folder,state_filename);
                end
            catch ME
                warning('Multi-type StateOccupancy: %s',ME.message);
            end
            if ~isempty(stateFig) && isgraphics(stateFig)
                close(stateFig);
            end
        else
            fprintf('Figure already exists, skipped: %s\n',state_out_path);
        end
    end
end
%==========================================================================
% FIGURE MULTI-TYPES : chaque type reprend ses deux panneaux, puis overlap.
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
            all_ages = [all_ages; type_data(i).Ages(:)]; %#ok<AGROW>
        end
    end
    all_ages = unique(all_ages(isfinite(all_ages)),'sorted');
    if isempty(all_ages)
        return;
    end
    figHeight = max(520*nTypes + 430,1100);
    figHandle = figure('Color','w', ...
        'Name',sprintf('multi_type_%s_type_figures_and_overlap',def.Field), ...
        'Units','pixels','Position',[20 30 1800 figHeight]);
    tl = tiledlayout(figHandle,nTypes+1,2, ...
        'TileSpacing','compact','Padding','compact');
    title(tl,sprintf('%s - comparison between types',def.Name), ...
        'Interpreter','none','FontWeight','bold','FontSize',17);
    for i = 1:nTypes
        current_type = char(string(type_data(i).Name));
        records = type_data(i).Records;
        ages = type_data(i).Ages;
        ax_left = nexttile(tl,(i-1)*2+1);
        hold(ax_left,'on');
        [by_age,~,~,~] = collect_metric_by_age(records,ages,def.Field);
        if has_any_metric_values(by_age)
            violin_colors = get_violin_colors_by_age(records,ages,legend_table,current_type,'');
            plot_violin_by_age(ax_left,ages,by_age,violin_colors);
            plot_seizure_metric_markers(ax_left,records,def.Field);
        else
            text(ax_left,0.5,0.5,'No data','Units','normalized', ...
                'HorizontalAlignment','center','VerticalAlignment','middle');
        end
        format_custom_age_axis(ax_left,ages(:),cellstr(compose('P%g',ages(:))));
        title(ax_left,sprintf('%s | distribution de toutes les valeurs par age',current_type), ...
            'Interpreter','none','FontWeight','bold');
        ylabel(ax_left,def.Unit,'Interpreter','none','FontWeight','bold');
        xlabel(ax_left,'Age');
        grid(ax_left,'off');
        ax_right = nexttile(tl,(i-1)*2+2);
        hold(ax_right,'on');
        animal_stats = collect_individual_animal_stats(records,ages,def.Field, ...
            current_type,'',legend_table,'type');
        plot_individual_animal_medians(ax_right,animal_stats,ages,'type');
        plot_population_moving_average(ax_right,animal_stats,15);
        format_age_axis(ax_right,ages);
        ylabel(ax_right,def.Unit,'Interpreter','none','FontWeight','bold');
        xlabel(ax_right,'Age');
        title(ax_right,sprintf('%s | trajectoires individuelles + moyenne glissante 15 jours',current_type), ...
            'Interpreter','none','FontWeight','bold');
        grid(ax_right,'off');
    end
    ax_overlap = nexttile(tl,[1 2]);
    hold(ax_overlap,'on');
    handles = gobjects(0,1);
    labels = cell(0,1);
    for i = 1:nTypes
        current_type = char(string(type_data(i).Name));
        records = type_data(i).Records;
        type_color = get_type_overlap_color(current_type,i,nTypes);
        [~,~,medians,stds] = collect_metric_by_age(records,all_ages,def.Field);
        if ~any(isfinite(medians))
            continue;
        end
        h = plot_overlap_continuous_with_std_band( ...
            ax_overlap,all_ages,medians,stds,type_color,current_type);
        plot_seizure_metric_markers(ax_overlap,records,def.Field);
        if ~isempty(h) && isgraphics(h)
            handles(end+1,1) = h; %#ok<AGROW>
            labels{end+1,1} = current_type; %#ok<AGROW>
        end
    end
    format_age_axis(ax_overlap,all_ages);
    ylabel(ax_overlap,def.Unit,'Interpreter','none','FontWeight','bold');
    xlabel(ax_overlap,'Age');
    title(ax_overlap,'Overlap des medianes globales par type','FontWeight','bold');
    grid(ax_overlap,'off');
    if ~isempty(handles)
        legend(ax_overlap,handles,labels,'Location','eastoutside','Interpreter','none');
    else
        text(ax_overlap,0.5,0.5,'No overlap data','Units','normalized', ...
            'HorizontalAlignment','center','VerticalAlignment','middle');
    end
end
function h = plot_overlap_continuous_with_std_band( ...
        ax,ages,medians,stds,line_color,display_name)
    h = gobjects(0,1);
    x = ages(:);
    y = medians(:);
    s = stds(:);
    good = isfinite(x) & isfinite(y);
    if ~any(good)
        return;
    end
    xx = x(good);
    yy = y(good);
    ss = s(good);
    ss(~isfinite(ss)) = 0;
    ss = max(ss,0);
    [xx,order_idx] = sort(xx);
    yy = yy(order_idx);
    ss = ss(order_idx);
    if numel(xx) >= 2
        patch(ax,[xx; flipud(xx)],[yy+ss; flipud(yy-ss)], ...
            line_color,'FaceAlpha',0.15,'EdgeColor','none', ...
            'HandleVisibility','off');
    end
    h = plot(ax,xx,yy,'-o', ...
        'Color',line_color, ...
        'MarkerEdgeColor',line_color, ...
        'MarkerFaceColor','w', ...
        'LineWidth',2, ...
        'MarkerSize',6, ...
        'DisplayName',display_name);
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
            color = [0.85 0.20 0.20];
        case 'SHAM'
            color = [0.00 0.45 0.74];
        case 'WT'
            color = [0.20 0.60 0.25];
        otherwise
            fallback = lines(max(nTypes,3));
            color = fallback(min(idx,size(fallback,1)),:);
    end
end
%==========================================================================
% FIGURE SYNTHETIQUE DES ETATS
%==========================================================================
function figHandle = make_state_occupancy_figure(records,ages,order_mode,current_type,current_line)
    figHandle = [];
    [mean_occ,median_occ,q25_occ,q75_occ,n_occ] = collect_state_occupancy_by_age(records,ages);
    if ~any(n_occ > 0)
        return;
    end
    state_colors = [0.85 0.25 0.20; 0.68 0.68 0.68; 0.20 0.45 0.80];
    state_labels = {'Sustained','Basal','Silent'};
    figHandle = figure('Color','w', ...
        'Name',sprintf('%s_StateOccupancy_%s',current_type,order_mode), ...
        'Units','pixels','Position',[30 60 1650 760]);
    tl = tiledlayout(figHandle,1,2,'TileSpacing','compact','Padding','compact');
    if strcmpi(order_mode,'line') && ~isempty(current_line)
        title(tl,sprintf('%s | %s | State occupancy',current_type,current_line), ...
            'Interpreter','none','FontWeight','bold','FontSize',16);
    else
        title(tl,sprintf('%s | State occupancy',current_type), ...
            'Interpreter','none','FontWeight','bold','FontSize',16);
    end
    ax1 = nexttile(tl,1);
    hold(ax1,'on');
    good = n_occ > 0 & all(isfinite(mean_occ),2);
    if any(good)
        hBar = bar(ax1,ages(good),mean_occ(good,:),'stacked','BarWidth',0.82);
        for s = 1:3
            hBar(s).FaceColor = state_colors(s,:);
            hBar(s).EdgeColor = 'none';
            hBar(s).DisplayName = state_labels{s};
        end
        ylim(ax1,[0 1.08]);
        plot_seizure_age_markers(ax1,records,1.035);
        legend(ax1,hBar,state_labels,'Location','best','Interpreter','none');
    else
        text(ax1,0.5,0.5,'No state occupancy data','Units','normalized', ...
            'HorizontalAlignment','center','VerticalAlignment','middle');
    end
    format_age_axis(ax1,ages);
    xlabel(ax1,'Age');
    ylabel(ax1,'Fraction of valid time');
    title(ax1,'Mean state composition','FontWeight','bold');
    grid(ax1,'off');
    ax2 = nexttile(tl,2);
    hold(ax2,'on');
    handles = gobjects(0,1);
    for s = 1:3
        x = ages(:);
        y = median_occ(:,s);
        q1 = q25_occ(:,s);
        q3 = q75_occ(:,s);
        valid = isfinite(x) & isfinite(y);
        if ~any(valid)
            continue;
        end
        xx = x(valid);
        yy = y(valid);
        qq1 = q1(valid);
        qq3 = q3(valid);
        good_band = isfinite(qq1) & isfinite(qq3);
        if nnz(good_band) >= 2
            xb = xx(good_band);
            lo = qq1(good_band);
            hi = qq3(good_band);
            patch(ax2,[xb; flipud(xb)],[hi; flipud(lo)],state_colors(s,:), ...
                'FaceAlpha',0.12,'EdgeColor','none','HandleVisibility','off');
        end
        h = plot(ax2,xx,yy,'-o','Color',state_colors(s,:), ...
            'MarkerEdgeColor',state_colors(s,:),'MarkerFaceColor','w', ...
            'LineWidth',2,'MarkerSize',6,'DisplayName',state_labels{s});
        plot_state_seizure_markers(ax2,records,s);
        handles(end+1,1) = h; %#ok<AGROW>
    end
    ylim(ax2,[0 1]);
    format_age_axis(ax2,ages);
    xlabel(ax2,'Age');
    ylabel(ax2,'Fraction of valid time');
    title(ax2,'Median state occupancy + IQR','FontWeight','bold');
    if ~isempty(handles)
        legend(ax2,handles,'Location','best','Interpreter','none');
    end
    grid(ax2,'off');
end
function figHandle = make_multi_type_state_occupancy_figure(type_data)
    figHandle = [];
    if isempty(type_data)
        return;
    end
    all_ages = [];
    for i = 1:numel(type_data)
        all_ages = [all_ages; type_data(i).Ages(:)]; %#ok<AGROW>
    end
    all_ages = unique(all_ages(isfinite(all_ages)),'sorted');
    if isempty(all_ages)
        return;
    end
    figHandle = figure('Color','w', ...
        'Name','multi_type_StateOccupancy_comparison', ...
        'Units','pixels','Position',[20 60 1800 620]);
    tl = tiledlayout(figHandle,1,3,'TileSpacing','compact','Padding','compact');
    title(tl,'State occupancy - comparison between types', ...
        'Interpreter','none','FontWeight','bold','FontSize',16);
    state_fields = {'Sustained','Basal','Silent'};
    state_idx = [1 2 3];
    for s = 1:3
        ax = nexttile(tl,s);
        hold(ax,'on');
        handles = gobjects(0,1);
        labels = cell(0,1);
        for i = 1:numel(type_data)
            [~,median_occ,q25_occ,q75_occ,n_occ] = ...
                collect_state_occupancy_by_age(type_data(i).Records,all_ages);
            y = median_occ(:,state_idx(s));
            q1 = q25_occ(:,state_idx(s));
            q3 = q75_occ(:,state_idx(s));
            valid = n_occ > 0 & isfinite(y);
            if ~any(valid)
                continue;
            end
            xx = all_ages(valid);
            yy = y(valid);
            qq1 = q1(valid);
            qq3 = q3(valid);
            c = get_type_overlap_color(type_data(i).Name,i,numel(type_data));
            good_band = isfinite(qq1) & isfinite(qq3);
            if nnz(good_band) >= 2
                xb = xx(good_band);
                lo = qq1(good_band);
                hi = qq3(good_band);
                patch(ax,[xb; flipud(xb)],[hi; flipud(lo)],c, ...
                    'FaceAlpha',0.10,'EdgeColor','none','HandleVisibility','off');
            end
            h = plot(ax,xx,yy,'-o','Color',c,'MarkerEdgeColor',c, ...
                'MarkerFaceColor','w','LineWidth',2,'MarkerSize',6, ...
                'DisplayName',char(string(type_data(i).Name)));
            plot_state_seizure_markers(ax,type_data(i).Records,state_idx(s));
            handles(end+1,1) = h; %#ok<AGROW>
            labels{end+1,1} = char(string(type_data(i).Name)); %#ok<AGROW>
        end
        ylim(ax,[0 1]);
        format_age_axis(ax,all_ages);
        xlabel(ax,'Age');
        ylabel(ax,'Fraction of valid time');
        title(ax,state_fields{s},'FontWeight','bold');
        grid(ax,'off');
        if ~isempty(handles)
            [~,ia] = unique(labels,'stable');
            legend(ax,handles(ia),labels(ia),'Location','best','Interpreter','none');
        end
    end
end
function [mean_occ,median_occ,q25_occ,q75_occ,n_occ] = collect_state_occupancy_by_age(records,ages)
    nAges = numel(ages);
    mean_occ = nan(nAges,3);
    median_occ = nan(nAges,3);
    q25_occ = nan(nAges,3);
    q75_occ = nan(nAges,3);
    n_occ = zeros(nAges,1);
    for a = 1:nAges
        age_records = records([records.AgeValue] == ages(a));
        rows = zeros(0,3);
        for r = 1:numel(age_records)
            sustained = flatten_metric_values(age_records(r).MeanSustainedTimeFraction);
            basal = flatten_metric_values(age_records(r).MeanBasalTimeFraction);
            silent = flatten_metric_values(age_records(r).MeanSilentTimeFraction);
            n = min([numel(sustained),numel(basal),numel(silent)]);
            if n < 1
                continue;
            end
            current = [sustained(1:n),basal(1:n),silent(1:n)];
            valid = all(isfinite(current),2);
            current = current(valid,:);
            if isempty(current)
                continue;
            end
            totals = sum(current,2);
            valid = isfinite(totals) & totals > 0;
            current = current(valid,:);
            totals = totals(valid);
            if isempty(current)
                continue;
            end
            current = current ./ totals;
            rows = [rows; current]; %#ok<AGROW>
        end
        if isempty(rows)
            continue;
        end
        n_occ(a) = size(rows,1);
        mean_occ(a,:) = mean(rows,1,'omitnan');
        median_occ(a,:) = median(rows,1,'omitnan');
        for s = 1:3
            q25_occ(a,s) = local_percentile(rows(:,s),25);
            q75_occ(a,s) = local_percentile(rows(:,s),75);
        end
    end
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
            title(ax2,'Trajectoires par animal +/- ecart-type + moyenne glissante 15 jours', ...
                'FontWeight','bold');
        else
            title(ax2,'Trajectoires par animal + moyenne glissante 15 jours', ...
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
        'SustainedCellProportion', [], ...
        'MeanSustainedPeriodsPerCell', [], ...
        'MeanSustainedFrequency', [], ...
        'MeanSustainedTimeFraction', [], ...
        'SilentCellProportion', [], ...
        'MeanSilentPeriodsPerCell', [], ...
        'MeanSilenceDuration', [], ...
        'MeanSilentTimeFraction', [], ...
        'MeanBasalTimeFraction', [], ...
        'SCEParticipationFrequency', [], ...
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
            rec.SustainedCellProportion = get_nested_record_value(current_results, ...
                {'gcamp_plane','activity','SustainedCellProportion'}, m, nRec);
            rec.MeanSustainedPeriodsPerCell = get_nested_record_value(current_results, ...
                {'gcamp_plane','activity','MeanSustainedPeriodsPerCell'}, m, nRec);
            rec.MeanSustainedFrequency = get_nested_record_value(current_results, ...
                {'gcamp_plane','activity','MeanSustainedFrequency'}, m, nRec);
            rec.MeanSustainedTimeFraction = get_nested_record_value(current_results, ...
                {'gcamp_plane','activity','MeanSustainedTimeFraction'}, m, nRec);
            rec.SilentCellProportion = get_nested_record_value(current_results, ...
                {'gcamp_plane','activity','SilentCellProportion'}, m, nRec);
            rec.MeanSilentPeriodsPerCell = get_nested_record_value(current_results, ...
                {'gcamp_plane','activity','MeanSilentPeriodsPerCell'}, m, nRec);
            rec.MeanSilenceDuration = get_nested_record_value(current_results, ...
                {'gcamp_plane','activity','MeanSilenceDuration'}, m, nRec);
            rec.MeanSilentTimeFraction = get_nested_record_value(current_results, ...
                {'gcamp_plane','activity','MeanSilentTimeFraction'}, m, nRec);
            rec.MeanBasalTimeFraction = get_nested_record_value(current_results, ...
                {'gcamp_plane','activity','MeanBasalTimeFraction'}, m, nRec);
            rec.SCEParticipationFrequency = get_nested_record_value(current_results, ...
                {'gcamp_plane','SCEs','FrequencyPerCell'}, m, nRec);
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
        token = regexp(current_path,'TSeries-[^\\/]+','match','once');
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
        y = median(v,'omitnan');
        if ~isfinite(y)
            continue;
        end
        plot(ax,records(r).AgeValue,y,'*', ...
            'Color',[0.90 0.00 0.00], ...
            'MarkerSize',11, ...
            'LineWidth',1.8, ...
            'HandleVisibility','off');
    end
end
function plot_seizure_age_markers(ax,records,y_value)
    if isempty(records) || ~isfield(records,'HadSeizure') || ~isfinite(y_value)
        return;
    end
    seizure_ages = [];
    for r = 1:numel(records)
        if logical(records(r).HadSeizure) && isfinite(records(r).AgeValue)
            seizure_ages(end+1,1) = records(r).AgeValue; %#ok<AGROW>
        end
    end
    if isempty(seizure_ages)
        return;
    end
    seizure_ages = unique(seizure_ages,'stable');
    plot(ax,seizure_ages,repmat(y_value,size(seizure_ages)),'*', ...
        'Color',[0.90 0.00 0.00], ...
        'MarkerSize',11, ...
        'LineWidth',1.8, ...
        'HandleVisibility','off');
end
function plot_state_seizure_markers(ax,records,state_index)
    if isempty(records) || ~isfield(records,'HadSeizure') || ~ismember(state_index,1:3)
        return;
    end
    state_fields = {'MeanSustainedTimeFraction','MeanBasalTimeFraction','MeanSilentTimeFraction'};
    for r = 1:numel(records)
        if ~logical(records(r).HadSeizure) || ~isfinite(records(r).AgeValue)
            continue;
        end
        values = cell(1,3);
        for s = 1:3
            values{s} = flatten_metric_values(records(r).(state_fields{s}));
        end
        n = min(cellfun(@numel,values));
        if n < 1
            continue;
        end
        current = [values{1}(1:n),values{2}(1:n),values{3}(1:n)];
        current = current(all(isfinite(current),2),:);
        if isempty(current)
            continue;
        end
        totals = sum(current,2);
        valid = isfinite(totals) & totals > 0;
        current = current(valid,:);
        totals = totals(valid);
        if isempty(current)
            continue;
        end
        current = current ./ totals;
        y = median(current(:,state_index),'omitnan');
        if ~isfinite(y)
            continue;
        end
        plot(ax,records(r).AgeValue,y,'*', ...
            'Color',[0.90 0.00 0.00], ...
            'MarkerSize',11, ...
            'LineWidth',1.8, ...
            'HandleVisibility','off');
    end
end
%==========================================================================
% DEFINITIONS DES METRIQUES GCaMP
%==========================================================================
function defs = gcamp_metric_definitions()
    defs = struct( ...
        'Field', { ...
            'Frequency', 'Correlation', 'Coupling', ...
            'SustainedCellProportion', ...
            'MeanSustainedPeriodsPerCell', ...
            'MeanSustainedFrequency', ...
            'SilentCellProportion', ...
            'MeanSilentPeriodsPerCell', ...
            'MeanSilenceDuration', ...
            'SCEParticipationFrequency', ...
            'MotionModulationIndex', ...
            'MotionModulatedFraction'}, ...
        'Name', { ...
            'Activity frequency', ...
            'Maximum pairwise Pearson correlation', ...
            'Coupling to population mean (max |r|, +/- 0.5 s)', ...
            'Cells with >= 1 sustained period', ...
            'Mean sustained periods per cell', ...
            'Mean sustained-state frequency', ...
            'Cells with >= 1 silent period', ...
            'Mean silent periods per cell', ...
            'Mean silence duration', ...
            'SCE participation frequency', ...
            'Motion modulation index', ...
            'Fraction of locomotion-modulated neurons (MMI > 0)'}, ...
        'Unit', { ...
            'events / min / cell', ...
            'Pearson r', ...
            'max |Pearson r|', ...
            'proportion', ...
            'periods / cell', ...
            'Hz', ...
            'proportion', ...
            'periods / cell', ...
            's', ...
            'SCE participations / min / cell', ...
            '(f_active - f_inactive) / (f_active + f_inactive)', ...
            'fraction'});
end
%==========================================================================
% PAR AGE
%==========================================================================
function [by_age, animals_by_age, medians, stds] = collect_metric_by_age(records, ages, field_name)
    nAges = numel(ages);
    by_age = cell(nAges,1);
    animals_by_age = cell(nAges,1);
    medians = nan(nAges,1);
    stds = nan(nAges,1);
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
                stds(a) = std(values, 0, 'omitnan');
            else
                stds(a) = 0;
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
        'medians',nan(numel(ages),1), ...
        'fit_medians',nan(numel(ages),1), ...
        'stds',nan(numel(ages),1), ...
        'seizure_ages',zeros(0,1), ...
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
                    stats.seizure_medians(end+1,1) = median(v,'omitnan'); %#ok<AGROW>
                else
                    fit_vals = [fit_vals; v(:)]; %#ok<AGROW>
                end
            end
            vals = vals(isfinite(vals));
            fit_vals = fit_vals(isfinite(fit_vals));
            if ~isempty(vals)
                stats.medians(a) = median(vals, 'omitnan');
                if numel(vals) >= 2
                    stats.stds(a) = std(vals, 0, 'omitnan');
                else
                    stats.stds(a) = 0;
                end
            end
            if ~isempty(fit_vals)
                stats.fit_medians(a) = median(fit_vals,'omitnan');
            end
        end
        animal_stats(i) = stats;
    end
end
%==========================================================================
% TRACES DES MEDIANES INDIVIDUELLES + SD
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
        if isfield(animal_stats(i),'fit_medians')
            y = double(animal_stats(i).fit_medians(:));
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
        y = stats.medians(:);
        s = stats.stds(:);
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
        % Ecart-type individuel UNIQUEMENT pour les figures par lignee.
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
        if isfield(stats,'seizure_ages') && isfield(stats,'seizure_medians') && ...
                ~isempty(stats.seizure_ages) && ~isempty(stats.seizure_medians)
            nSeizure = min(numel(stats.seizure_ages),numel(stats.seizure_medians));
            sx = double(stats.seizure_ages(1:nSeizure));
            sy = double(stats.seizure_medians(1:nSeizure));
            validSeizure = isfinite(sx) & isfinite(sy);
            if any(validSeizure)
                plot(ax,sx(validSeizure),sy(validSeizure),'*', ...
                    'Color',[0.90 0.00 0.00], ...
                    'MarkerSize',11, ...
                    'LineWidth',1.8, ...
                    'HandleVisibility','off');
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
% MEDIANE GLOBALE + BANDEAU SD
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
        {'gcamp_plane','activity','SustainedCellProportion'}, ...
        {'gcamp_plane','activity','MeanSustainedPeriodsPerCell'}, ...
        {'gcamp_plane','activity','MeanSustainedFrequency'}, ...
        {'gcamp_plane','activity','MeanSustainedTimeFraction'}, ...
        {'gcamp_plane','activity','SilentCellProportion'}, ...
        {'gcamp_plane','activity','MeanSilentPeriodsPerCell'}, ...
        {'gcamp_plane','activity','MeanSilenceDuration'}, ...
        {'gcamp_plane','activity','MeanSilentTimeFraction'}, ...
        {'gcamp_plane','activity','MeanBasalTimeFraction'}, ...
        {'gcamp_plane','activity','MotionModulationIndex'}, ...
        {'gcamp_plane','activity','MotionModulatedFraction'}, ...
        {'gcamp_plane','SCEs','FrequencyPerCell'} ...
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
        tok = regexp(char(age_raw), '\d+(\\.\d+)?', 'match', 'once');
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
    safe_name = regexprep(safe_name, '[<>:"/\\\\|?*]', '_');
    safe_name = strrep(safe_name, ' ', '_');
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
