function [F0, noise_est, valid_cells, DF_sg, DF_raw, Raster, ...
          Acttmp2, MAct, thresholds, opts, ...
          has_new_outputs, selected_signal, ...
          selection_summary, ...
          comment_modified, recording_keep_out, recording_keep_modified, ...
          isort1_plane, isort2_plane, Sm_plane, isort_motion_plane, ...
          metric_comments_out, metric_comments_modified] = ...
    peak_detection_tuner( ...
        type, ...
        line, ...
        animal, ...
        date, ...
        age, ...
        plane, ...
        F, ...
        fs_plane, ...
        fs_motion, ...
        synchronous_frames, ...
        viewer_mode, ...
        DF_sg, ...
        DF_raw, ...
        F0, ...
        noise_est, ...
        Acttmp2, ...
        Raster, ...
        thresholds, ...
        valid_cells, ...
        cell_type, ...
        ops, ...
        suite2p_path, ...
        iscell_idx, ...
        stat, ...
        masks, ...
        outlines_x, ...
        outlines_y, ...
        electroporated_indices, ...
        meanImg, ...
        gcamp_TSeries_path, ...
        camera_folder, ...
        behavior_frame_limit, ...
        deviation, ...
        bad_segs, ...
        motion_energy, ...
        speed_active, ...
        metadata, ...
        gcamp_output_folder, ...
        output_folder, ...
        selection_summary_saved, ...
        comment_saved, ...
        isort1_saved, ...
        isort2_saved, ...
        Sm_saved, ...
        recording_keep_saved, ...
        first_stim_frame_global, ...
        include_stims, ...
        stim_frames_global, ...
        recap_comment_saved, ...
        auto_confirm_after_processing, ...
        isort_motion_saved, ...
        metrics_context, ...
        metric_comments_saved, detection_mode, saved_detection_opts)
    if nargin < 55 || isempty(saved_detection_opts), saved_detection_opts = struct(); end
    saved_mode = 'prominence';
    if isfield(saved_detection_opts,'detection_mode')
        saved_mode = saved_detection_opts.detection_mode;
    end
    if nargin < 54 || isempty(detection_mode)
        if viewer_mode, detection_mode = saved_mode; else, detection_mode = 'deconvolution'; end
    end
    detection_mode = char(string(detection_mode));
    if ~any(strcmp(detection_mode,{'prominence','deconvolution'}))
        error('Unknown detection_mode: %s',detection_mode);
    end
    mode_changed = viewer_mode && ~strcmp(detection_mode,saved_mode);
    use_cascade = strcmp(detection_mode,'deconvolution');
    %==============================================================
    % Options
    %==============================================================
    opts = struct( ...
        'detection_mode', detection_mode, ...
        'window_size_s',         120, ...
        'savgol_win_ms',         300, ...
        'savgol_poly',             3, ...
        'refrac_ms',             300, ...
        'prominence_factor',       1, ...
        'min_n_peaks_cutoff',     10, ...
        'min_mask_um2',           50, ...
        'min_mask_connectivity', 0.80);
    opts = ...
        convert_opts_ms_to_frames( ...
            opts, ...
            fs_plane);
    selection_summary = struct();
    comment_modified = false;
    recording_keep_out = [];
    recording_keep_modified = false;
    isort1_plane = [];
    isort2_plane = [];
    Sm_plane = [];
    isort_motion_plane = [];
    % Les trois indices sont relatifs aux LIGNES du DF deja sauvegarde.
    % L'ordre d'origine est conserve pour toute la duree du Viewer.
    if nargin < 42, isort1_saved = []; end
    if nargin < 43, isort2_saved = []; end
    if nargin < 44, Sm_saved = []; end
    if nargin < 45, recording_keep_saved = []; end
    if nargin < 46, first_stim_frame_global = []; end
    if nargin < 47 || isempty(include_stims), include_stims = false; end
    if nargin < 48, stim_frames_global = []; end
    % Commentaire issu exclusivement de recap_all_animal, jamais du
    % selection_summary de detection. L'argument est facultatif pour
    % conserver la compatibilite des anciens appels.
    if nargin < 49 || isempty(recap_comment_saved)
        recap_comment_saved = '';
    elseif isstring(recap_comment_saved)
        recap_comment_saved = char(recap_comment_saved(1));
    elseif iscell(recap_comment_saved)
        recap_comment_saved = char(string(recap_comment_saved{1}));
    end
    % Reprocessing after clear_outputs_requested is intentionally
    % non-interactive at the confirmation stage: once the new cutoff,
    % manual overrides and final sort are ready, save immediately.
    if nargin < 50 || isempty(auto_confirm_after_processing)
        auto_confirm_after_processing = false;
    else
        auto_confirm_after_processing = ...
            logical(auto_confirm_after_processing(1));
    end
    if nargin < 51
        isort_motion_saved = [];
    end
    if nargin < 52 || isempty(metrics_context) || ~isstruct(metrics_context)
        metrics_context = struct();
    end
    if nargin < 53
        metric_comments_saved = struct();
    end
    metric_comments_saved = normalize_metric_comments(metric_comments_saved);
    metric_comments_out = metric_comments_saved;
    metric_comments_modified = default_metric_comment_flags();
    % The tuner always works with full-length signals and returns full
    % outputs; the caller saves them before cropping its returned data.
    include_stims = logical(include_stims(1));
    if ~isempty(first_stim_frame_global)
        first_stim_frame_global = double(first_stim_frame_global(1));
        if ~isfinite(first_stim_frame_global)
            first_stim_frame_global = [];
        else
            first_stim_frame_global = round(first_stim_frame_global);
        end
    end
    if nargin < 40 || isempty(selection_summary_saved)
        selection_summary_saved = struct();
    end
    % Ancien summary conserve comme reference, sans meta temporelle.
    selection_summary_saved = ...
        strip_selection_summary_temporal_fields(selection_summary_saved);
    if nargin < 41 || isempty(comment_saved)
        comment_saved = '';
    end
    % Compatibilite avec un ancien appel sans argument comment_saved.
    % Un commentaire explicitement fourni, meme vide, est prioritaire.
    if nargin < 41 && ...
            isstruct(selection_summary_saved) && ...
            isfield(selection_summary_saved,'comment') && ...
            ~isempty(selection_summary_saved.comment)
        comment_saved = ...
            selection_summary_saved.comment;
    end
    if isstring(comment_saved)
        comment_saved = char(comment_saved);
    elseif iscell(comment_saved) && ~isempty(comment_saved)
        comment_saved = comment_saved{1};
    end
    if isempty(comment_saved)
        comment_saved = '';
    end
    % Statut propre au PLAN courant : [] = non evalue, 1 = keep, 0 = rejected.
    % Independent de la selection des cellules et des autres plans.
    if isempty(recording_keep_saved) && isstruct(selection_summary_saved) && ...
            isfield(selection_summary_saved,'recording_keep')
        recording_keep_saved = selection_summary_saved.recording_keep;
    end
    recording_keep_saved = normalize_recording_keep(recording_keep_saved);
    %==============================================================
    % PREPROCESSING
    %==============================================================
    window_size = ...
        opts.window_size;
    % Sauvegarder les indices des cellules retenues AVANT toute
    % reconstruction Viewer.
    valid_cells_saved_input = ...
        valid_cells;
    if viewer_mode
        %==========================================================
        % VIEWER : DF SAUVEGARDE = REFERENTIEL
        %
        % Hypothese du pipeline :
        %   - DF_sg / DF_raw / F0 sont sauvegardes AVANT tout crop ;
        %   - les matrices sauvegardees contiennent toutes les cellules ;
        %   - aucun remapping ni controle par rapport a F n'est necessaire.
        %
        % F reste disponible uniquement comme source brute si un parametre
        % impose ulterieurement un vrai recalcul de DF/F0.
        %==========================================================
        if isempty(DF_sg)
            error( ...
                'peak_detection_tuner:MissingViewerDF', ...
                'Viewer : DF_sg sauvegarde est vide.');
        end
        if mode_changed
            assert(~isempty(DF_raw),'Changing detection mode requires saved raw DF/F.');
            if use_cascade
                opts = run_tuner_cascade(DF_raw,fs_plane,bad_segs,opts);
                DF_sg = DF_raw;
            else
                DF_sg = savgol_transform(DF_raw,opts);
            end
            Raster = [];
            Acttmp2 = [];
            thresholds = [];
        elseif use_cascade
            opts.cascade_counts = saved_detection_opts.cascade_counts;
            opts.cascade_model = saved_detection_opts.cascade_model;
            opts.cascade_model_Hz = saved_detection_opts.cascade_model_Hz;
            opts.cascade_input_Hz = saved_detection_opts.cascade_input_Hz;
            if isfield(saved_detection_opts,'cascade_noise_levels')
                opts.cascade_noise_levels = saved_detection_opts.cascade_noise_levels;
            end
            assert(isequal(size(opts.cascade_counts),size(DF_raw)), ...
                'Saved CASCADE counts and raw DF dimensions differ.');
            DF_sg = DF_raw;
        end
        nCells_full = ...
            size(DF_sg,1);
        %==========================================================
        % Indices originaux des cellules conservees
        %==========================================================
        viewer_valid_indices = [];
        if ~isempty(valid_cells_saved_input)
            viewer_valid_indices = ...
                round( ...
                    double( ...
                        valid_cells_saved_input(:)));
        elseif isstruct(selection_summary_saved)
            viewer_valid_indices = ...
                get_valid_cells_from_selection_summary( ...
                    selection_summary_saved, ...
                    nCells_full);
        end
        viewer_valid_indices = ...
            viewer_valid_indices( ...
                isfinite(viewer_valid_indices) & ...
                viewer_valid_indices >= 1 & ...
                viewer_valid_indices <= nCells_full);
        viewer_valid_indices = ...
            unique( ...
                viewer_valid_indices, ...
                'stable');
        %==========================================================
        % Quality
        %
        % Calculee directement a partir du DF/noise sauvegardes.
        % Aucun F_processing / savgol_transform / estimate_noise ici.
        %==========================================================
        [ ...
            ~, ...
            SNR, ...
            score, ...
            cells_sorted_by_quality, ...
            ~, ...
            ~, ...
            ~ ...
        ] = ...
            compute_snr_quality( ...
                DF_sg, ...
                noise_est, ...
                opts, ...
                bad_segs);
    else
        [DF_raw, F0] = ...
            F_processing( ...
                F, ...
                bad_segs, ...
                fs_plane, ...
                window_size);
        if use_cascade
            DF_sg = DF_raw;
            opts = run_tuner_cascade(DF_raw, fs_plane, bad_segs, opts);
        else
            DF_sg = savgol_transform(DF_raw, opts);
        end
        noise_est = ...
            estimate_noise( ...
                DF_raw);
        [ ...
            ~, ...
            SNR, ...
            score, ...
            cells_sorted_by_quality, ...
            ~, ...
            ~, ...
            ~ ...
        ] = ...
            compute_snr_quality( ...
                DF_sg, ...
                noise_est, ...
                opts, ...
                bad_segs);
    end
    %==============================================================
    % POPULATIONS
    %
    % F est normalement F_combined.
    %
    % Combined       = toutes les cellules
    % Electroporated = electroporated_indices
    % GCaMP          = complément
    %
    % Aucun recalcul de DF/F0 lors d'un changement de population.
    %==============================================================
    if viewer_mode
        nCells = ...
            size(DF_sg,1);
    else
        nCells = ...
            size(F,1);
    end
    % Migration automatique des anciens selection_summary vers le
    % format minimal. Les décisions manuelles sont conservées.
    [selection_summary_saved, ~] = ...
        normalize_selection_summary(selection_summary_saved,nCells);
    electroporated_indices = ...
        normalize_electroporated_indices( ...
            electroporated_indices, ...
            nCells);
    if strcmpi(cell_type, 'combined')
        selected_signal = ...
            'combined';
    elseif strcmpi(cell_type, 'electroporated')
        selected_signal = ...
            'electroporated';
    else
        selected_signal = ...
            'gcamp';
    end
    %==============================================================
    % TITRE
    %==============================================================
    title_parts = {};
    if viewer_mode
        title_parts{end+1} = '[VIEWER MODE]';
    end
    title_parts{end+1} = ...
        upper(selected_signal);
    if ~isempty(type)
        title_parts{end+1} = ...
            char(string(type));
    end
    if ~isempty(line)
        title_parts{end+1} = ...
            char(string(line));
    end
    if ~isempty(animal)
        title_parts{end+1} = ...
            char(string(animal));
    end
    if ~isempty(date)
        title_parts{end+1} = ...
            char(string(date));
    end
    if ~isempty(age)
        title_parts{end+1} = ...
            char(string(age));
    end
    if ~isempty(plane) && ...
            isnumeric(plane) && ...
            isfinite(plane)
        title_parts{end+1} = ...
            sprintf( ...
                'Plane %d', ...
                round(plane) - 1);
    end
    winTitle = ...
        strjoin( ...
            title_parts, ...
            ' | ');
    %==============================================================
    % GUI
    %==============================================================
    fig = ...
        figure( ...
            'Name', 'Peak detection tuner', ...
            'NumberTitle', 'off', ...
            'Color', [.97 .97 .98]);
    % La barre native de la figure reste volontairement courte.
    set(fig,'Name','Peak detection tuner');
    set( ...
        fig, ...
        'KeyPressFcn', ...
        @(~,evnt) navigate_cells(fig, evnt));
    set( ...
        fig, ...
        'CloseRequestFcn', ...
        @(src,~) finalize_and_close( ...
            src, ...
            synchronous_frames));
    ctrl_panel = ...
        uipanel( ...
            'Parent', fig, ...
            'Units', 'normalized', ...
            'Position', [0.01 0.05 0.22 0.92], ...
            'Title', 'Contrôles', ...
            'FontSize', 10, ...
            'Tag', 'ctrl_panel');
    %==============================================================
    % APPDATA GLOBAL
    %==============================================================
    setappdata(fig, 'fs_plane', fs_plane);
    setappdata(fig, 'fs_motion', fs_motion);
    setappdata(fig, 'include_stims', include_stims);
    setappdata(fig, 'first_stim_frame_global', first_stim_frame_global);
    setappdata(fig, 'stim_frames_global', stim_frames_global);
    setappdata(fig, 'F_raw', F);
    setappdata(fig, 'DF_sg', DF_sg);
    setappdata(fig, 'DF_raw', DF_raw);
    setappdata(fig, 'F0', F0);
    setappdata(fig, 'noise_est', noise_est);
    setappdata(fig, 'SNR', SNR);
    setappdata(fig, 'score_quality', score);
    setappdata(fig, 'opts', opts);
    % Etat initial pour tester les modifications REELLES du Viewer :
    % deplacer un curseur puis revenir a sa valeur d'origine ne compte pas.
    initial_opts = opts;
    initial_opts.detection_mode = saved_mode;
    if ~viewer_mode, initial_opts = opts; end
    setappdata(fig, 'opts_initial', initial_opts);
    setappdata(fig,'suite2p_path',suite2p_path);
    setappdata(fig, 'selected_signal', selected_signal);
    % Tri de PRESENTATION uniquement. Le tri sauvegarde dans les resultats
    % reste celui de raster_processing, independamment de cette option.
    setappdata(fig,'navigation_sort_mode','similarity');
    %==============================================================
    % COMMENTAIRE
    %==============================================================
    % Deux sources strictement separees :
    % - comment : commentaire editable de la detection / results_*.mat ;
    % - recap_comment : commentaire du recap, affichage seul en en-tete.
    setappdata(fig, 'comment', comment_saved);
    setappdata(fig, 'recap_comment', recap_comment_saved);
    setappdata( ...
        fig, ...
        'comment_modified', ...
        false);
    setappdata( ...
        fig, ...
        'electroporated_indices', ...
        electroporated_indices);
    setappdata(fig, 'viewer_mode', viewer_mode);
    setappdata(fig, 'metrics_context', metrics_context);
    setappdata(fig, 'metric_comments', metric_comments_saved);
    setappdata(fig, 'metric_comments_modified', default_metric_comment_flags());
    setappdata(fig, 'synchronous_frames', synchronous_frames);
    setappdata(fig, 'last_frequency_metrics', struct());
    setappdata(fig, 'last_state_metrics', struct());
    setappdata(fig, 'last_burst_metrics', struct()); % compatibilite temporaire
    setappdata(fig, 'last_network_metrics', struct());
    setappdata(fig, 'last_motion_modulation_metrics', struct());
    setappdata(fig, 'last_sce_metrics', struct());
    %==============================================================
    % CONFIRMATION DE LA SÉLECTION
    %
    % false :
    %   fermeture de la fenêtre = aucune nouvelle sortie
    %
    % true :
    %   bouton "Confirmer sélection" utilisé
    %==============================================================
    setappdata( ...
        fig, ...
        'selection_confirmed', ...
        false);
    setappdata(fig,'selection_modified',false);
    setappdata(fig,'recording_keep',recording_keep_saved);
    setappdata(fig,'recording_keep_initial',recording_keep_saved);
    setappdata(fig,'recording_keep_modified',false);
    setappdata(fig,'recording_keep_metadata_commit',false);
    % A Viewer with no effective user edit cannot confirm merely because
    % it was opened. Only changed selection, parameters or Keep/Reject do.
    setappdata(fig,'detection_params_modified',mode_changed);
    setappdata(fig,'viewer_changed_param_fields',{});
    %==============================================================
    % STATUTS DE SÉLECTION
    %
    % manual_status :
    %    0 = aucune décision
    %   +1 = gardée manuellement
    %   -1 = exclue manuellement
    %
    % cutoff_status :
    %    0 = non évaluée
    %   +1 = passe cutoff
    %   -1 = échoue cutoff
    %==============================================================
    manual_status_init = ...
        zeros(nCells,1);
    cutoff_status_init = ...
        zeros(nCells,1);
    % Anciennes décisions MANUELLES :
    %   - TOUJOURS restaurées comme référence dès qu'un ancien
    %     selection_summary compatible existe, quel que soit le mode ;
    %   - un clear outputs ne doit donc jamais perdre ces décisions ;
    %   - une nouvelle détection recalcule le cutoff automatique mais
    %     conserve les keep/exclude manuels précédents.
    %
    % L'ancien cutoff automatique, lui, n'est restauré qu'en Viewer.
    use_saved_manual_status = ...
        isstruct(selection_summary_saved);
    if use_saved_manual_status && ...
            isfield(selection_summary_saved,'manual_status') && ...
            ~isempty(selection_summary_saved.manual_status)
        tmp = ...
            selection_summary_saved.manual_status(:);
        if numel(tmp) == nCells
            manual_status_init = tmp;
        end
    end
    if viewer_mode && ...
            isstruct(selection_summary_saved) && ...
            isfield(selection_summary_saved,'cutoff_status') && ...
            ~isempty(selection_summary_saved.cutoff_status)
        tmp = ...
            selection_summary_saved.cutoff_status(:);
        if numel(tmp) == nCells
            cutoff_status_init = tmp;
        end
    end
    setappdata( ...
        fig, ...
        'manual_status', ...
        manual_status_init);
    setappdata( ...
        fig, ...
        'cutoff_status', ...
        cutoff_status_init);
    setappdata( ...
        fig, ...
        'selection_summary_saved', ...
        selection_summary_saved);
    %==============================================================
    % QUALITY PERCENTILE
    %==============================================================
    score_quality_percentile = ...
        nan(size(score));
    valid_score = ...
        isfinite(score);
    [~, order_score] = ...
        sort( ...
            score(valid_score), ...
            'ascend');
    tmp = ...
        nan( ...
            sum(valid_score), ...
            1);
    if ~isempty(tmp)
        tmp(order_score) = ...
            linspace( ...
                0, ...
                100, ...
                sum(valid_score));
    end
    score_quality_percentile(valid_score) = ...
        tmp;
    setappdata( ...
        fig, ...
        'score_quality_percentile', ...
        score_quality_percentile);
    %==============================================================
    % AUTRES APPDATA
    %==============================================================
    setappdata(fig, 'motion_energy', motion_energy);
    setappdata(fig, 'speed_active', speed_active);
    setappdata(fig, 'deviation', deviation);
    setappdata(fig, 'bad_segs', bad_segs);
    setappdata( ...
        fig, ...
        'cells_sorted_by_quality', ...
        cells_sorted_by_quality);
    setappdata(fig, 'stat', stat);
    setappdata(fig, 'meanImg', meanImg);
    setappdata(fig, 'metadata', metadata);
    setappdata(fig, 'ops', ops);
    setappdata(fig, 'gcamp_output_folder', gcamp_output_folder);
    setappdata(fig, 'output_folder', output_folder);
    setappdata(fig, 'cell_type', cell_type);
    setappdata( ...
        fig, ...
        'initial_cell_count', ...
        nCells);
    setappdata(fig, 'gcamp_TSeries_path', gcamp_TSeries_path);
    %==============================================================
    % BEHAVIOR MOVIE
    %
    % camera_folder pointe vers le dossier contenant cam_crop.tif.
    % Le TIFF complet n'est jamais charge en RAM : seules les frames
    % demandees sont lues a la volee avec la classe Tiff.
    %
    % motion_energy / speed_active arrivent maintenant COMPLETS depuis
    % run_gcamp_peak_detection. Aucun crop pre-stimulation n'est fait
    % avant l'ouverture du Viewer.
    %==============================================================
    behavior_movie_path = '';
    camera_folder_value = ...
        camera_folder;
    while iscell(camera_folder_value)
        if isempty(camera_folder_value)
            camera_folder_value = '';
            break;
        end
        camera_folder_value = ...
            camera_folder_value{1};
    end
    if isstring(camera_folder_value)
        camera_folder_value = char(camera_folder_value);
    end
    if ischar(camera_folder_value) && ...
            ~isempty(camera_folder_value)
        behavior_movie_path = ...
            fullfile( ...
                camera_folder_value, ...
                'cam_crop.tif');
    end
    setappdata( ...
        fig, ...
        'behavior_movie_path', ...
        behavior_movie_path);
    setappdata( ...
        fig, ...
        'behavior_frame_limit', ...
        behavior_frame_limit);
    setappdata(fig, 'type', type);
    setappdata(fig, 'line', line);
    setappdata(fig, 'animal', animal);
    setappdata(fig, 'date', date);
    setappdata(fig, 'age', age);
    setappdata(fig, 'plane', plane);
    if viewer_mode
        % Reference temporelle UNIQUE du Viewer : DF sauvegarde complet.
        % F est seulement une reserve brute pour le preprocessing.
        nFramesViewer = ...
            size(DF_sg,2);
    else
        nFramesViewer = ...
            size(F,2);
    end
    setappdata( ...
        fig, ...
        'total_frame_count', ...
        nFramesViewer);
    setappdata(fig, 'masks', masks);
    setappdata( ...
        fig, ...
        'outlines_x', ...
        outlines_x);
    setappdata( ...
        fig, ...
        'outlines_y', ...
        outlines_y);
    %==============================================================
    % VIEWER SAVED DATA
    %
    % DF_sg sauvegarde est le referentiel complet du Viewer.
    %
    % Les nouveaux results_*.mat contiennent Raster / Acttmp2 / thresholds
    % pour TOUTES les cellules. Pour compatibilite avec les anciens
    % resultats qui ne contenaient les pics que des valid_cells, les pics
    % des cellules rejetees sont reconstruits ici depuis DF_sg sauvegarde.
    %
    % Aucun F_processing et aucune comparaison/remapping avec F.
    %==============================================================
    if viewer_mode
        nCells_view = ...
            size(DF_sg,1);
        nFrames_view = ...
            size(DF_sg,2);
        valid_cells_tmp = ...
            round( ...
                double( ...
                    valid_cells_saved_input(:)));
        if isempty(valid_cells_tmp) && ...
                isstruct(selection_summary_saved)
            valid_cells_tmp = ...
                get_valid_cells_from_selection_summary( ...
                    selection_summary_saved, ...
                    nCells_view);
        end
        valid_cells_tmp = ...
            valid_cells_tmp( ...
                isfinite(valid_cells_tmp) & ...
                valid_cells_tmp >= 1 & ...
                valid_cells_tmp <= nCells_view);
        valid_cells_tmp = ...
            unique( ...
                valid_cells_tmp, ...
                'stable');
        Raster_view = ...
            false(nCells_view,nFrames_view);
        if ~isempty(Raster)
            nRowsCopy = ...
                min(nCells_view,size(Raster,1));
            nFramesCopy = ...
                min(nFrames_view,size(Raster,2));
            Raster_view( ...
                1:nRowsCopy, ...
                1:nFramesCopy) = ...
                logical( ...
                    Raster( ...
                        1:nRowsCopy, ...
                        1:nFramesCopy));
        end
        Acttmp2_view = ...
            cell(nCells_view,1);
        if iscell(Acttmp2)
            nCopy = ...
                min(nCells_view,numel(Acttmp2));
            Acttmp2_view(1:nCopy) = ...
                Acttmp2(1:nCopy);
        end
        thresholds_view = ...
            nan(nCells_view,1);
        if ~isempty(thresholds)
            thresholds_tmp = ...
                thresholds(:);
            nCopy = ...
                min(nCells_view,numel(thresholds_tmp));
            thresholds_view(1:nCopy) = ...
                thresholds_tmp(1:nCopy);
        end
        rejected_mask = ...
            true(nCells_view,1);
        rejected_mask(valid_cells_tmp) = ...
            false;
        rejected_ids = ...
            find(rejected_mask);
        if mode_changed, rejected_ids = (1:nCells_view).'; end
        for cid = rejected_ids(:).'
            x_detect = ...
                DF_sg(cid,:).';
            if isempty(x_detect) || ...
                    all(~isfinite(x_detect))
                continue;
            end
            sigma = ...
                noise_est(cid);
            if ~isfinite(sigma) || ...
                    sigma <= 0
                sigma = ...
                    std( ...
                        x_detect, ...
                        'omitnan');
            end
            if ~isfinite(sigma) || ...
                    sigma <= 0
                sigma = eps;
            end
            out = ...
                detect_peaks_cell_core( ...
                    x_detect, ...
                    sigma, ...
                    opts, ...
                    bad_segs, cid);
            Raster_view(cid,:) = ...
                false;
            Acttmp2_view{cid} = ...
                out.locs_raw;
            thresholds_view(cid) = ...
                out.threshold;
            if ~isempty(out.locs_raw)
                Raster_view( ...
                    cid, ...
                    out.locs_raw) = ...
                    true;
            end
        end
        setappdata(fig,'Raster_saved',Raster_view);
        setappdata(fig,'Acttmp2_saved',Acttmp2_view);
        setappdata(fig,'thresholds_saved',thresholds_view);
        setappdata(fig,'valid_cells_saved',valid_cells_tmp);
    else
        setappdata(fig,'Raster_saved',Raster);
        setappdata(fig,'Acttmp2_saved',Acttmp2);
        setappdata(fig,'thresholds_saved',thresholds);
        setappdata(fig,'valid_cells_saved',valid_cells);
    end
    % En Viewer, valid_cells reste la source de verite de la selection
    % EFFECTIVE chargee. En revanche, manual_status conserve INTEGRALEMENT
    % la reference des anciennes decisions manuelles, meme si elle est
    % historiquement differente de valid_cells.
    %
    % Ainsi :
    %   - viewer_kept_mask pilote ce qui est actuellement garde/exclu ;
    %   - manual_status reste une trace persistante des decisions humaines ;
    %   - aucun ancien keep/exclude manuel n'est efface automatiquement.
    if viewer_mode
        initial_kept = false(nCells,1);
        initial_kept(valid_cells_tmp) = true;
        manual_status_init = manual_status_init(:);
        setappdata(fig,'manual_status',manual_status_init);
        setappdata(fig,'viewer_initial_kept_mask',initial_kept);
        setappdata(fig,'viewer_kept_mask',initial_kept);
        % Une decision par ID ORIGINAL de Combined (NaN = inchangee).
        setappdata(fig,'viewer_cell_decisions',nan(nCells,1));
        setappdata(fig,'viewer_initial_manual_status',manual_status_init);
    end
    % Viewer : charger la permutation sauvegardee sans la recalculer.
    % Rejet : simple suppression de ligne. Confirmation : nouveau tri.
    if viewer_mode
        initialize_peak_raster_sort(fig,valid_cells_tmp, ...
            isort1_saved,isort2_saved,Sm_saved,true);
        initialize_motion_energy_sort( ...
            fig,valid_cells_tmp,isort_motion_saved,true);
    end
    %==============================================================
    % ISCELL DISPLAY
    %==============================================================
    iscell_idx_display = ...
        nan(nCells,1);
    % iscell_idx provient de Suite2p GCaMP : ne pas attribuer cet
    % indice a une cellule electroporee sans correspondance valide.
    if ~isempty(iscell_idx) && ...
            ~strcmpi(cell_type,'electroporated')
        iscell_idx = ...
            iscell_idx(:);
        if strcmpi(cell_type,'combined') && ...
                ~isempty(electroporated_indices)
            is_electroporated = ...
                false(nCells,1);
            is_electroporated( ...
                electroporated_indices) = true;
            gcamp_rows = ...
                find( ...
                    ~is_electroporated);
            if numel(gcamp_rows) == numel(iscell_idx)
                iscell_idx_display(gcamp_rows) = iscell_idx;
            end
        else
            n = ...
                min( ...
                    nCells, ...
                    numel(iscell_idx));
            iscell_idx_display(1:n) = ...
                iscell_idx(1:n);
        end
    end
    setappdata( ...
        fig, ...
        'iscell_idx_display', ...
        iscell_idx_display);
    %==============================================================
    % MASK METRICS
    %==============================================================
    pixel_size_um = NaN;
    mask_sizes = ...
        nan(nCells,1);
    mask_connectivity_ratio = ...
        nan(nCells,1);
    if ~isempty(masks) && ...
            (isnumeric(masks) || islogical(masks)) && ...
            ndims(masks) >= 3
        try
            if isstruct(metadata) && ...
                    isfield(metadata,'PixelSize_um') && ...
                    ~isempty(metadata.PixelSize_um)
                px = ...
                    metadata.PixelSize_um;
                if isnumeric(px)
                    pixel_size_um = ...
                        double(px(1));
                elseif iscell(px) && ...
                        ~isempty(px)
                    pixel_size_um = ...
                        double(px{1});
                end
            end
        catch
            pixel_size_um = NaN;
        end
        nCells_masks = ...
            min( ...
                size(masks,1), ...
                nCells);
        for i = 1:nCells_masks
            current_mask = ...
                squeeze(masks(i,:,:)) > 0;
            if isempty(current_mask) || ...
                    ~any(current_mask(:))
                continue;
            end
            npix = ...
                sum(current_mask(:));
            if isfinite(pixel_size_um) && ...
                    pixel_size_um > 0
                mask_sizes(i) = ...
                    npix * ...
                    pixel_size_um^2;
            end
            CC = ...
                bwconncomp( ...
                    current_mask, ...
                    8);
            if CC.NumObjects > 0
                comp_sizes = ...
                    cellfun( ...
                        @numel, ...
                        CC.PixelIdxList);
                mask_connectivity_ratio(i) = ...
                    max(comp_sizes) / ...
                    sum(comp_sizes);
            end
        end
    end
    setappdata(fig, 'pixel_size_um', pixel_size_um);
    setappdata(fig, 'mask_sizes', mask_sizes);
    setappdata( ...
        fig, ...
        'mask_connectivity_ratio', ...
        mask_connectivity_ratio);
    %==============================================================
    % CALLBACKS
    %==============================================================
    if viewer_mode
        % En Viewer, on ne relance pas le cutoff automatique.
        validate_cb = @(~,~) [];
    else
        validate_cb = ...
            @(~,~) validate_selection_filter(fig);
    end
    % Sélection manuelle autorisée en mode normal ET en Viewer.
    keep_cb = ...
        @(~,~) keep_cell(fig);
    exclude_cb = ...
        @(~,~) exclude_cell(fig);
    % Le bouton de confirmation est distingué d'une simple fermeture
    % de fenêtre afin d'éviter toute sauvegarde accidentelle.
    finalize_cb = ...
        @(~,~) confirm_selection_and_close( ...
            fig, ...
            synchronous_frames);
    %==============================================================
    % NAVIGATION
    %==============================================================
    % Navigation et identifiants cote a cote dans le panneau de controle.
    % Deux lignes permettent d'afficher les indices sans chevauchement.
    uicontrol( ...
        'Parent', ctrl_panel, ...
        'Style', 'text', ...
        'String', sprintf('Navigation cellule\n(1 / %d)', nCells), ...
        'Units', 'normalized', ...
        'Position', [0.05 0.950 0.40 0.043], ...
        'Tag', 'lbl_nav_cell', ...
        'HorizontalAlignment', 'left', ...
        'BackgroundColor', [.97 .97 .98], ...
        'FontSize', 9, ...
        'FontWeight', 'bold');
    % Identifiants fixes du référentiel Combined / Suite2p, avec accès
    % direct par saisie. Entrée dans un carré déplace la navigation vers
    % la cellule demandée sans modifier son statut manuel.
    uicontrol( ...
        'Parent', ctrl_panel, ...
        'Style', 'text', ...
        'String', '', ...
        'Units', 'normalized', ...
        'Position', [0.47 0.950 0.27 0.043], ...
        'Tag', 'lbl_nav_identification', ...
        'HorizontalAlignment', 'left', ...
        'BackgroundColor', [.97 .97 .98], ...
        'FontSize', 9, ...
        'FontWeight', 'bold');
    uicontrol( ...
        'Parent', ctrl_panel, ...
        'Style', 'edit', ...
        'String', '', ...
        'Units', 'normalized', ...
        'Position', [0.76 0.973 0.18 0.020], ...
        'Tag', 'edit_goto_combined', ...
        'HorizontalAlignment', 'center', ...
        'BackgroundColor', 'white', ...
        'FontSize', 9, ...
        'TooltipString', 'Entrer un indice Combined puis appuyer sur Entrée', ...
        'KeyReleaseFcn', @(src,evnt) goto_identifier_keyrelease( ...
            fig,src,evnt,'combined'));
    uicontrol( ...
        'Parent', ctrl_panel, ...
        'Style', 'edit', ...
        'String', '', ...
        'Units', 'normalized', ...
        'Position', [0.76 0.950 0.18 0.020], ...
        'Tag', 'edit_goto_iscell', ...
        'HorizontalAlignment', 'center', ...
        'BackgroundColor', 'white', ...
        'FontSize', 9, ...
        'TooltipString', 'Entrer un indice iscell (0-based) puis appuyer sur Entrée', ...
        'KeyReleaseFcn', @(src,evnt) goto_identifier_keyrelease( ...
            fig,src,evnt,'iscell'));
    % Trois tris exclusifs, avec la similarité sélectionnée à l'ouverture.
    quality_tip = 'Du score de qualité le plus faible au plus élevé';
    if use_cascade
        quality_tip = 'Bruit CASCADE : des cellules les plus bruitées aux moins bruitées';
    end
    uicontrol( ...
        'Parent',ctrl_panel, ...
        'Style','togglebutton', ...
        'String','Qualité', ...
        'Units','normalized', ...
        'Position',[0.05 0.913 0.27 0.032], ...
        'Value',0, ...
        'Tag','cb_navigation_quality', ...
        'TooltipString',quality_tip, ...
        'Callback',@(src,~) select_navigation_sort(fig,src,'quality'));
    uicontrol( ...
        'Parent',ctrl_panel, ...
        'Style','togglebutton', ...
        'String','Similarité', ...
        'Units','normalized', ...
        'Position',[0.34 0.913 0.29 0.032], ...
        'Value',1, ...
        'Tag','cb_navigation_similarity', ...
        'Callback',@(src,~) select_navigation_sort(fig,src,'similarity'));
    uicontrol( ...
        'Parent',ctrl_panel, ...
        'Style','togglebutton', ...
        'String','Motion', ...
        'Units','normalized', ...
        'Position',[0.66 0.913 0.29 0.032], ...
        'Value',0, ...
        'Tag','cb_navigation_motion', ...
        'TooltipString','Tri décroissant selon corrélation Pearson DF/F - motion energy', ...
        'Callback',@(src,~) select_navigation_sort(fig,src,'motion'));
    if nCells > 1
        step_small = ...
            1 / (nCells - 1);
        step_big = ...
            min( ...
                1, ...
                10 / (nCells - 1));
    else
        step_small = 1;
        step_big = 1;
    end
    uicontrol( ...
        'Parent', ctrl_panel, ...
        'Style', 'slider', ...
        'Min', 1, ...
        'Max', max(1,nCells), ...
        'Value', 1, ...
        'SliderStep', [step_small step_big], ...
        'Units', 'normalized', ...
        'Position', [0.05 0.861 0.90 0.045], ...
        'Tag', 'sldr_nav_cell', ...
        'Callback',@(src,~) queue_cell_navigation(fig,'main'));
        % uicontrol.Callback intervient normalement au relachement. La
        % navigation couteuse est en plus regroupee apres les clics rapides.
    %==============================================================
    % BOUTONS DE POPULATION A ETAT
    %==============================================================
    signal_panel = ...
        uipanel( ...
            'Parent', ctrl_panel, ...
            'Units', 'normalized', ...
            'Position', [0.05 0.710 0.90 0.140], ...
            'Title', 'Population', ...
            'FontSize', 9);
    has_electroporated_population = ...
        ~isempty(electroporated_indices);
    has_gcamp_population = ...
        numel(electroporated_indices) < nCells;
    if strcmpi(cell_type,'combined')
        enable_gcamp = ...
            on_off(has_gcamp_population);
        enable_electroporated = ...
            on_off(has_electroporated_population);
        enable_combined = ...
            'on';
    elseif strcmpi(cell_type,'electroporated')
        enable_gcamp = 'off';
        enable_electroporated = 'on';
        enable_combined = 'off';
    else
        enable_gcamp = 'on';
        enable_electroporated = 'off';
        enable_combined = 'off';
    end
    uicontrol( ...
        'Parent', signal_panel, ...
        'Style', 'togglebutton', ...
        'String', 'GCaMP', ...
        'Units', 'normalized', ...
        'Position', [0.02 0.76 0.27 0.18], ...
        'Value', strcmp(selected_signal,'gcamp'), ...
        'Enable', enable_gcamp, ...
        'Tag', 'cb_population_gcamp', ...
        'Callback', ...
        @(src,~) select_population_toggle( ...
            fig, ...
            src, ...
            'gcamp'));
    uicontrol( ...
        'Parent', signal_panel, ...
        'Style', 'togglebutton', ...
        'String', 'Electroporated', ...
        'Units', 'normalized', ...
        'Position', [0.30 0.76 0.40 0.18], ...
        'Value', strcmp(selected_signal,'electroporated'), ...
        'Enable', enable_electroporated, ...
        'Tag', 'cb_population_electroporated', ...
        'Callback', ...
        @(src,~) select_population_toggle( ...
            fig, ...
            src, ...
            'electroporated'));
    uicontrol( ...
        'Parent', signal_panel, ...
        'Style', 'togglebutton', ...
        'String', 'Combined', ...
        'Units', 'normalized', ...
        'Position', [0.70 0.76 0.28 0.18], ...
        'Value', strcmp(selected_signal,'combined'), ...
        'Enable', enable_combined, ...
        'Tag', 'cb_population_combined', ...
        'Callback', ...
        @(src,~) select_population_toggle( ...
            fig, ...
            src, ...
            'combined'));
    % Option d'AFFICHAGE uniquement : la selection sauvegardee ne change pas.
    % Par defaut la navigation parcourt uniquement les cellules retenues.
    setappdata(fig,'show_rejected_cells',false);
    uicontrol( ...
        'Parent',signal_panel, ...
        'Style','checkbox', ...
        'String','Show rejected cells', ...
        'Units','normalized', ...
        'Position',[0.02 0.52 0.95 0.18], ...
        'Value',0, ...
        'Tag','cb_show_rejected_cells', ...
        'Callback',@(src,~) toggle_show_rejected_cells(fig,src));
    %==============================================================
    % ACTIONS DE SELECTION : DANS LE PANNEAU POPULATION
    %==============================================================
    uicontrol( ...
        'Parent', signal_panel, ...
        'Style', 'pushbutton', ...
        'String', 'Garder cellule', ...
        'Units', 'normalized', ...
        'Position', [0.02 0.08 0.46 0.36], ...
        'BackgroundColor', [0.10 0.60 0.10], ...
        'ForegroundColor', 'w', ...
        'FontWeight', 'bold', ...
        'FontSize', 11, ...
        'Callback', keep_cb);
    uicontrol( ...
        'Parent', signal_panel, ...
        'Style', 'pushbutton', ...
        'String', 'Exclure cellule', ...
        'Units', 'normalized', ...
        'Position', [0.52 0.08 0.46 0.36], ...
        'BackgroundColor', [0.80 0.15 0.15], ...
        'ForegroundColor', 'w', ...
        'FontWeight', 'bold', ...
        'FontSize', 11, ...
        'Callback', exclude_cb);
    %==============================================================
    % LECTURE DES FILMS : commandes communes dans le panneau gauche.
    % Trois boutons a etat independants, tous relaches par defaut.
    % Un clic maintient le bouton enfonce ; un second clic le relache.
    % Aucun impact sur la detection.
    %==============================================================
    setappdata(fig,'movie_cell_enabled',false);
    setappdata(fig,'movie_behavior_enabled',false);
    setappdata(fig,'movie_full_enabled',false);
    % Overlay optionnel : toutes les cellules de la population affichee.
    % Par defaut, seul le contour de la cellule courante est dessine.
    setappdata(fig,'movie_show_population_overlays',false);
    setappdata(fig,'full_movie_popup_overlay_cache',[]);
    % Cadence adaptative, avec acceleration possible jusqu'a 2x si
    % le rendu suit, dans la limite du plafond de 60 images/s.
    % Le lecteur reduit son debit si la lecture TIFF / mise a jour des
    % deux films prend du temps ; aucune frame n'est sautee pour rattraper
    % une horloge reelle. Le temps global reste celui de l'acquisition.
    setappdata(fig,'movie_playback_fps_max',60);
    % Vitesse demandee par l'utilisateur : 1 = vitesse d'acquisition,
    % 0.25 = quatre fois plus lent, 2 = deux fois plus rapide.
    % La regulation adaptative peut ralentir si le rendu ne suit pas.
    setappdata(fig,'movie_playback_speed_factor',1);
    % Moyennage temporel d'affichage des reg_tif (1x = brut).
    % Applique une moyenne glissante des N dernieres frames calcium,
    % sans decimation ni modification du temps global ou des analyses.
    setappdata(fig,'movie_frame_average_factor',1);
    setappdata(fig,'roi_movie_average_cache',[]);
    setappdata(fig,'movie_playback_adaptive',[]);
    setappdata(fig,'cell_navigation_debounce_timer',[]);
    setappdata(fig,'cell_navigation_pending_kind','');
    setappdata(fig,'cell_navigation_pending_value',[]);
    movie_controls_panel = uipanel( ...
        'Parent',ctrl_panel, ...
        'Units','normalized', ...
        'Position',[0.05 0.585 0.90 0.115], ...
        'Title','Film', ...
        'FontSize',9, ...
        'Tag','panel_movie_controls');
    % Ordre des films : Champ complet -> Cellule -> Comportement.
    uicontrol( ...
        'Parent',movie_controls_panel, ...
        'Style','togglebutton', ...
        'String','Champ complet', ...
        'Units','normalized', ...
        'Position',[0.020 0.50 0.34 0.43], ...
        'Value',0, ...
        'Tag','cb_movie_full', ...
        'TooltipString','Afficher / retirer le film calcique plein champ dans le pop-up', ...
        'Callback',@(src,~) movie_selection_changed(fig,src,'full'));
    % Checkbox sous Champ complet : overlay des cellules de la population
    % active (GCaMP, Electroporated ou Combined), sans filtrage keep/reject.
    uicontrol( ...
        'Parent',movie_controls_panel, ...
        'Style','checkbox', ...
        'String','Show overlays', ...
        'Units','normalized', ...
        'Position',[0.025 0.07 0.34 0.32], ...
        'Value',0, ...
        'FontSize',8, ...
        'Tag','cb_movie_population_overlays', ...
        'TooltipString', ...
            ['Afficher les contours de toutes les cellules de la ' ...
             'population choisie dans Champ complet (vert = GCaMP, bleu = electroporee)'], ...
        'Callback',@(src,~) toggle_movie_population_overlays(fig,src));
    uicontrol( ...
        'Parent',movie_controls_panel, ...
        'Style','togglebutton', ...
        'String','Cellule', ...
        'Units','normalized', ...
        'Position',[0.365 0.50 0.23 0.43], ...
        'Value',0, ...
        'Tag','cb_movie_cell', ...
        'TooltipString','Afficher / retirer le film calcique zoome dans le pop-up', ...
        'Callback',@(src,~) movie_selection_changed(fig,src,'cell'));
    uicontrol( ...
        'Parent',movie_controls_panel, ...
        'Style','togglebutton', ...
        'String','Comportement', ...
        'Units','normalized', ...
        'Position',[0.600 0.50 0.38 0.43], ...
        'Value',0, ...
        'Tag','cb_movie_behavior', ...
        'TooltipString','Afficher / retirer le film comportemental dans le pop-up', ...
        'Callback',@(src,~) movie_selection_changed(fig,src,'behavior'));
    %==============================================================
    % PARAMETRES DE DETECTION : REPLIES PAR DEFAUT
    %==============================================================
    setappdata(fig,'detection_parameters_visible',false);
    uicontrol( ...
        'Parent',ctrl_panel, ...
        'Style','pushbutton', ...
        'String','Show detection parameters', ...
        'Units','normalized', ...
        'Position',[0.05 0.540 0.90 0.037], ...
        'FontWeight','bold', ...
        'Tag','btn_toggle_detection_parameters', ...
        'Callback',@(~,~) toggle_detection_parameters(fig));
    % Les sliders et leurs labels sont crees normalement afin de conserver
    % leurs valeurs/callbacks, mais restent invisibles jusqu'au clic.
    %==============================================================
    % MESURES : UN BOUTON OUVRE UNIQUEMENT LA FIGURE CORRESPONDANTE
    %==============================================================
    metrics_available = ...
        isstruct(metrics_context) && ...
        ~isempty(fieldnames(metrics_context));
    measure_panel = uipanel( ...
        'Parent',ctrl_panel, ...
        'Units','normalized', ...
        'Position',[0.05 0.425 0.90 0.105], ...
        'Title','Mesure', ...
        'FontSize',9, ...
        'Tag','panel_tuner_measure');
    uicontrol( ...
        'Parent',measure_panel, ...
        'Style','pushbutton', ...
        'String','Frequency', ...
        'Units','normalized', ...
        'Position',[0.01 0.54 0.25 0.38], ...
        'FontWeight','bold', ...
        'FontSize',8.5, ...
        'Enable',on_off(metrics_available), ...
        'Tag','btn_measure_frequency', ...
        'Callback',@(src,~) run_tuner_measure_from_button( ...
            fig,src,'frequency'));
    corr_width = 0.48;
    if use_cascade
        corr_width = 0.28;
        uicontrol('Parent',measure_panel,'Style','pushbutton', ...
            'String','Bursts','Units','normalized', ...
            'Position',[0.56 0.54 0.19 0.38],'FontWeight','bold', ...
            'FontSize',8.5,'Enable',on_off(metrics_available), ...
            'Tag','btn_measure_bursts', ...
            'Callback',@(src,~) run_tuner_measure_from_button(fig,src,'bursts'));
    end
    uicontrol( ...
        'Parent',measure_panel, ...
        'Style','pushbutton', ...
        'String','Correlations', ...
        'Units','normalized', ...
        'Position',[0.27 0.54 corr_width 0.38], ...
        'FontWeight','bold', ...
        'FontSize',8.5, ...
        'Enable',on_off(metrics_available), ...
        'Tag','btn_measure_pairwise', ...
        'Callback',@(src,~) run_tuner_measure_from_button( ...
            fig,src,'pairwise'));
    uicontrol( ...
        'Parent',measure_panel, ...
        'Style','pushbutton', ...
        'String','States', ...
        'Units','normalized', ...
        'Position',[0.76 0.54 0.23 0.38], ...
        'FontWeight','bold', ...
        'FontSize',8.5, ...
        'Enable',on_off(metrics_available), ...
        'Tag','btn_measure_states', ...
        'Callback',@(src,~) run_tuner_measure_from_button( ...
            fig,src,'states'));
    uicontrol( ...
        'Parent',measure_panel, ...
        'Style','pushbutton', ...
        'String','Motion modulation', ...
        'Units','normalized', ...
        'Position',[0.01 0.08 0.38 0.38], ...
        'FontWeight','bold', ...
        'FontSize',8.5, ...
        'Enable',on_off(metrics_available), ...
        'Tag','btn_measure_motion_modulation', ...
        'Callback',@(src,~) run_tuner_measure_from_button( ...
            fig,src,'motion_modulation'));
    uicontrol( ...
        'Parent',measure_panel, ...
        'Style','pushbutton', ...
        'String','SCEs', ...
        'Units','normalized', ...
        'Position',[0.40 0.08 0.17 0.38], ...
        'FontWeight','bold', ...
        'FontSize',8.5, ...
        'Enable',on_off(metrics_available), ...
        'Tag','btn_measure_sce', ...
        'Callback',@(src,~) run_tuner_measure_from_button( ...
            fig,src,'sce'));
    uicontrol( ...
        'Parent',measure_panel, ...
        'Style','pushbutton', ...
        'String','Clusters', ...
        'Units','normalized', ...
        'Position',[0.58 0.08 0.20 0.38], ...
        'FontWeight','bold', ...
        'FontSize',8.5, ...
        'Enable',on_off(metrics_available), ...
        'Tag','btn_measure_clusters', ...
        'Callback',@(src,~) run_tuner_measure_from_button( ...
            fig,src,'clusters'));
    % PSTH : bouton autonome, utilise les pics du plan et les stimulations
    % globales, sans modifier le traitement ni les metriques sauvegardees.
    setappdata(fig,'psth_figure',[]);
    uicontrol( ...
        'Parent',measure_panel, ...
        'Style','pushbutton', ...
        'String','PSTH', ...
        'Units','normalized', ...
        'Position',[0.79 0.08 0.20 0.38], ...
        'FontWeight','bold', ...
        'FontSize',8.5, ...
        'Enable',on_off(~isempty(stim_frames_global)), ...
        'Tag','btn_measure_psth', ...
        'TooltipString', ...
            'Carte de pics par bin autour des stimulations whiskers', ...
        'Callback',@(~,~) show_tuner_psth_figure(fig));
    % Les paramètres de détection gardent leur disposition verticale
    % pleine largeur. L'encadré Mesure peut être temporairement recouvert
    % quand les paramètres sont affichés.
    make_slider( ...
        ctrl_panel, ...
        fig, ...
        'Window size (sec)', ...
        'window_size_s', ...
        1, ...
        300, ...
        opts.window_size_s, ...
        [0.05 0.490 0.90 0.028]);
    make_slider( ...
        ctrl_panel, ...
        fig, ...
        'Prominence', ...
        'prominence_factor', ...
        0, ...
        1, ...
        1, ...
        [0.05 0.440 0.90 0.028]);
    make_slider( ...
        ctrl_panel, ...
        fig, ...
        'Réfractaire (ms)', ...
        'refrac_ms', ...
        0, ...
        5000, ...
        opts.refrac_ms, ...
        [0.05 0.390 0.90 0.028]);
    make_slider( ...
        ctrl_panel, ...
        fig, ...
        'SavGol window (ms)', ...
        'savgol_win_ms', ...
        100, ...
        3000, ...
        opts.savgol_win_ms, ...
        [0.05 0.340 0.90 0.028]);
    set_detection_parameters_visibility(fig,false);
    if use_cascade
        model_name = char(opts.cascade_model);
        smoothing = regexp(model_name,'_smoothing([\d.]+)ms(?:_|$)','tokens','once');
        smoothing_label = 'Lissage du modèle non renseigné';
        if ~isempty(smoothing)
            smoothing_label = sprintf('Lissage gaussien (σ) : %s ms',smoothing{1});
        end
        lines = {model_name, ...
            sprintf('Acquisition %.3g Hz  |  CASCADE %g Hz',fs_plane,opts.cascade_model_Hz), ...
            smoothing_label};
        set(measure_panel,'Position',[0.05 0.370 0.90 0.105]);
        set(findobj(fig,'Tag','btn_toggle_detection_parameters'), ...
            'Style','text','Callback',[],'Tag','cascade_model_info', ...
            'Position',[0.02 0.480 0.96 0.100],'FontSize',8.5, ...
            'FontWeight','normal','String',lines,'TooltipString',strjoin(lines,newline));
    end
    %==============================================================
    % REINITIALISER LES PARAMETRES DE DETECTION
    %==============================================================
    uicontrol( ...
        'Parent', ctrl_panel, ...
        'Style', 'pushbutton', ...
        'String', 'Réinitialiser', ...
        'Units', 'normalized', ...
        'Position', [0.05 0.275 0.90 0.035], ...
        'FontWeight', 'bold', ...
        'Tag', 'btn_reset_detection_params', ...
        'Visible', 'off', ...
        'Callback', ...
        @(~,~) reset_detection_params(fig));
    %==============================================================
    % COMMENTAIRE DE DETECTION (independant de recap_all)
    %==============================================================
    comment_panel = ...
        uipanel( ...
            'Parent', ctrl_panel, ...
            'Units', 'normalized', ...
            'Position', [0.05 0.160 0.90 0.115], ...
            'Title', 'Commentaire de détection', ...
            'FontSize', 9, ...
            'Tag', 'comment_panel');
    comment_display = ...
        comment_saved;
    if isempty(comment_display)
        comment_display = ...
            'Aucun commentaire';
    end
    uicontrol( ...
        'Parent', comment_panel, ...
        'Style', 'edit', ...
        'Units', 'normalized', ...
        'Position', [0.03 0.10 0.69 0.80], ...
        'String', comment_display, ...
        'HorizontalAlignment', 'left', ...
        'Max', 10, ...
        'Min', 0, ...
        'Enable', 'inactive', ...
        'BackgroundColor', [1 1 1], ...
        'Tag', 'txt_comment');
    uicontrol( ...
        'Parent', comment_panel, ...
        'Style', 'pushbutton', ...
        'String', 'Modifier', ...
        'Units', 'normalized', ...
        'Position', [0.75 0.25 0.22 0.50], ...
        'FontWeight', 'bold', ...
        'Tag', 'btn_edit_comment', ...
        'Callback', ...
        @(~,~) edit_peak_detection_comment(fig));
    %==============================================================
    % VOYANT DU PLAN COURANT (et non du statut d'une cellule)
    %==============================================================
    uicontrol('Parent',ctrl_panel,'Style','text', ...
        'String',sprintf('Plan %d :',plane-1),'Units','normalized', ...
        'Position',[0.05 0.107 0.30 0.030], ...
        'HorizontalAlignment','left','FontWeight','bold', ...
        'BackgroundColor',[.97 .97 .98]);
    uicontrol('Parent',ctrl_panel,'Style','text', ...
        'String',char(9679),'Units','normalized', ...
        'Position',[0.34 0.103 0.10 0.038], ...
        'Tag','lbl_recording_led','FontSize',17, ...
        'BackgroundColor',[.97 .97 .98]);
    uicontrol('Parent',ctrl_panel,'Style','pushbutton', ...
        'String','Keep','TooltipString','Keep recording', ...
        'Units','normalized', ...
        'Position',[0.45 0.100 0.25 0.043], ...
        'Tag','btn_keep_recording', ...
        'Callback',@(~,~) set_recording_keep(fig,1));
    uicontrol('Parent',ctrl_panel,'Style','pushbutton', ...
        'String','Reject','TooltipString','Rejected recording', ...
        'Units','normalized', ...
        'Position',[0.71 0.100 0.27 0.043], ...
        'Tag','btn_reject_recording', ...
        'Callback',@(~,~) set_recording_keep(fig,0));
    refresh_recording_keep_indicator(fig);
    %==============================================================
    % CONFIRMATION
    %==============================================================
    uicontrol( ...
        'Parent', ctrl_panel, ...
        'Style', 'pushbutton', ...
        'String', 'Confirmer sélection', ...
        'Units', 'normalized', ...
        'Position', [0.05 0.025 0.90 0.065], ...
        'BackgroundColor', [0.1 0.6 0.35], ...
        'ForegroundColor', 'w', ...
        'FontWeight', 'bold', ...
        'FontSize', 12, ...
        'Tag', 'btn_confirm_selection', ...
        'Enable',on_off(~viewer_mode), ...
        'Callback', finalize_cb);
    if viewer_mode
        % En revanche, les corrections manuelles sont autorisées.
        set( ...
            findobj(ctrl_panel,'String','Garder cellule'), ...
            'Enable','on');
        set( ...
            findobj(ctrl_panel,'String','Exclure cellule'), ...
            'Enable','on');
        % La confirmation reste bloquee avant un VRAI changement.
        % update_population_action_buttons() calcule ensuite cet etat.
    else
        set( ...
            findobj(ctrl_panel,'String','Reprocess'), ...
            'Enable','off');
    end
    update_population_action_buttons(fig);
    %==============================================================
    % AXES ET ENCADRES PRINCIPAUX
    %==============================================================
    % Reorganiser l'interface en trois blocs visuels distincts :
    % 1) raster + mean image complete,
    % 2) cellule individuelle (trace + ROI/film ROI),
    % 3) sous-graphes globaux + comportement.
    panel_raster = uipanel( ...
        'Parent',fig, ...
        'Units','normalized', ...
        'Position',[0.265 0.615 0.71 0.305], ...
        'Title','Raster', ...
        'FontWeight','bold', ...
        'BackgroundColor',[0.94 0.94 0.94], ...
        'Tag','panel_raster_mean');
    cell_position = [0.265 0.355 0.71 0.225];
    lower_position = [0.265 0.055 0.71 0.270];
    if use_cascade
        cell_position = [0.265 0.255 0.71 0.325];
        lower_position = [0.265 0.055 0.71 0.170];
    end
    panel_cell = uipanel( ...
        'Parent',fig, ...
        'Units','normalized', ...
        'Position',cell_position, ...
        'Title','Cellule individuelle', ...
        'FontWeight','bold', ...
        'BackgroundColor',[0.94 0.94 0.94], ...
        'Tag','panel_cell_detail');
    panel_lower = uipanel( ...
        'Parent',fig, ...
        'Units','normalized', ...
        'Position',lower_position, ...
        'Title','Sous-graphes', ...
        'FontWeight','bold', ...
        'BackgroundColor',[0.94 0.94 0.94], ...
        'Tag','panel_subgraphs_behavior');
    setappdata(fig,'panelRaster',panel_raster);
    setappdata(fig,'panelCell',panel_cell);
    setappdata(fig,'panelLower',panel_lower);
    % Bandeau AU-DESSUS du raster : identifiants a gauche, commentaire
    % du RECAPITULATIF uniquement a droite. Ne pas reutiliser le
    % commentaire de detection editable dans le panneau de gauche.
    panelRecordingHeader = uipanel( ...
        'Parent',fig, ...
        'Units','normalized', ...
        'Position',[0.265 0.925 0.710 0.064], ...
        'BorderType','etchedin', ...
        'BackgroundColor',[0.955 0.968 0.985], ...
        'Tag','panel_recording_header');
    setappdata(fig,'panelRecordingHeader',panelRecordingHeader);
    hViewerHeader = uicontrol( ...
        'Parent',panelRecordingHeader, ...
        'Style','text', ...
        'Units','normalized', ...
        'Position',[0.014 0.12 0.575 0.75], ...
        'String',winTitle, ...
        'HorizontalAlignment','left', ...
        'FontWeight','bold', ...
        'FontSize',11, ...
        'BackgroundColor',get(panelRecordingHeader,'BackgroundColor'), ...
        'Tag','txt_viewer_header');
    setappdata(fig,'hViewerHeader',hViewerHeader);
    recap_comment_display = recap_comment_saved;
    if isempty(recap_comment_display) || ...
            isempty(strtrim(recap_comment_display))
        recap_comment_display = 'Aucun commentaire recap associe au TSeries';
    end
    panelHeaderComment = uipanel( ...
        'Parent',panelRecordingHeader, ...
        'Units','normalized', ...
        'Position',[0.610 0.09 0.377 0.83], ...
        'Title','Commentaire du récapitulatif', ...
        'FontSize',9, ...
        'FontWeight','bold', ...
        'BackgroundColor',[1 1 1], ...
        'Tag','panel_header_comment');
    hHeaderComment = uicontrol( ...
        'Parent',panelHeaderComment, ...
        'Style','edit', ...
        'Units','normalized', ...
        'Position',[0.025 0.06 0.950 0.88], ...
        'String',recap_comment_display, ...
        'HorizontalAlignment','center', ...
        'Max',10, ...
        'Min',0, ...
        'Enable','inactive', ...
        'BackgroundColor',[1 1 1], ...
        'FontSize',9, ...
        'Tag','txt_header_comment');
    setappdata(fig,'hHeaderComment',hHeaderComment);
    % Le tuner principal n'affiche aucun film. Le raster reste aligne
    % avec la trace ; dans le panneau cellule, seule la mean image zoomee
    % de la cellule courante reste a droite de la trace.
    % Le raster reste lui aussi strictement aligne horizontalement avec
    % la trace DF/F, malgre l'espace volontairement libre a droite.
    pos_raster = [0.035 0.11 0.700 0.80];
    pos_trace  = [0.035 0.13 0.700 0.74];
    pos_roi    = [0.760 0.105 0.220 0.790];
    % Garder les sous-graphes exactement alignes avec la trace DF/F,
    % meme si la colonne de droite reste volontairement vide.
    pos_f0     = [0.035 0.72 0.700 0.17];
    pos_motion = [0.035 0.41 0.700 0.17];
    pos_dev    = [0.035 0.10 0.700 0.17];
    f0_parent = panel_lower;
    if use_cascade
        f0_parent = panel_cell;
        pos_trace = [0.035 0.48 0.700 0.42];
        pos_f0 = [0.035 0.20 0.700 0.19];
        pos_motion = [0.035 0.59 0.700 0.28];
        pos_dev = [0.035 0.13 0.700 0.28];
    end
    ax1 = ...
        axes( ...
            'Parent', panel_cell, ...
            'Units','normalized', ...
            'Position', pos_trace);
    %==============================================================
    % Un seul temps global partage par la ROI et la camera.
    % Un seul curseur temporel commun, deplacable par clic ou drag-and-drop.
    %==============================================================
    setappdata(fig,'shared_movie_time',0);
    setappdata(fig,'shared_movie_max_time',Inf);
    setappdata(fig,'shared_movie_cursor',[]);
    setappdata(fig,'shared_movie_cursor_f0',[]);
    setappdata(fig,'shared_movie_cursor_dev',[]);
    setappdata(fig,'shared_movie_cursor_motion',[]);
    setappdata(fig,'shared_movie_cursor_raster',[]);
    box(ax1,'on');
    set(ax1,'XTickLabelMode','auto','XTickMode','auto');
    xlabel(ax1,'Time (s)');
    ylabel(ax1,'\DeltaF/F (SavGol)');
    plot(ax1,NaN,NaN,'k-');
    hold(ax1,'on');
    axF0 = ...
        axes( ...
            'Parent', f0_parent, ...
            'Units','normalized', ...
            'Position', pos_f0);
    box(axF0,'on');
    if use_cascade
        ylabel(axF0,'PA / image');
        xlabel(axF0,'Time (s)');
    else
        ylabel(axF0,'F0');
    end
    if ~use_cascade, set(axF0,'XTickLabel',[]); end
    hold(axF0,'on');
    axDev = ...
        axes( ...
            'Parent', panel_lower, ...
            'Units','normalized', ...
            'Position', pos_dev);
    box(axDev,'on');
    ylabel(axDev,'Dev');
    set(axDev,'XTickLabel',[]);
    hold(axDev,'on');
    axMotion = ...
        axes( ...
            'Parent', panel_lower, ...
            'Units','normalized', ...
            'Position', pos_motion);
    box(axMotion,'on');
    ylabel(axMotion,'Motion');
    set(axMotion,'XTickLabel',[]);
    hold(axMotion,'on');
    % Deviation est maintenant l'axe inferieur : temps affiche ici seul.
    set(axDev,'XTickLabelMode','auto');
    xlabel(axDev,'Time (s)');
    % Raster trie en haut, aussi en nouvelle detection avant confirmation.
    axRaster = axes( ...
        'Parent',panel_raster, ...
        'Units','normalized', ...
        'Position',pos_raster, ...
        'Tag','ax_peak_raster');
    box(axRaster,'on');
    set(axRaster,'XTickLabelMode','auto','XTickMode','auto');
    xlabel(axRaster,'Time (s)');
    ylabel(axRaster,'Rang cellule');
    title(axRaster,'Raster trié des pics');
    % Curseur vertical dedie a la navigation dans les lignes du raster.
    % La fleche noire reste un indicateur uniquement : elle n'est plus
    % cliquable ni draggable. Le curseur est place entre le raster et la
    % colonne image/film de droite.
    % Sur Windows, les deux boutons d'extremite du slider vertical
    % occupent chacun approximativement une hauteur egale a sa largeur.
    % On fait donc depasser le controle d'un bouton au-dessus et en-dessous
    % du raster : la course utile du thumb correspond exactement a la
    % hauteur du raster et son centre reste aligne avec la fleche noire.
    raster_slider_width = 0.020;
    raster_slider_endcap = 0.030;
    raster_slider_x = ...
        pos_raster(1) + pos_raster(3) + 0.012;
    raster_slider_pos = [ ...
        raster_slider_x, ...
        pos_raster(2) - raster_slider_endcap, ...
        raster_slider_width, ...
        pos_raster(4) + 2*raster_slider_endcap];
    hRasterCellSlider = uicontrol( ...
        'Parent',panel_raster, ...
        'Style','slider', ...
        'Units','normalized', ...
        'Position',raster_slider_pos, ...
        'Min',0, ...
        'Max',1, ...
        'Value',1, ...
        'Enable','off', ...
        'Tag','raster_cell_slider', ...
        'TooltipString','Raster Combined : navigation dans la population selectionnee', ...
        'Callback',@(~,~) queue_cell_navigation(fig,'raster'));
    setappdata(fig,'hRasterCellSlider',hRasterCellSlider);
    %==============================================================
    % INFORMATIONS DE LA POPULATION COURANTE
    %==============================================================
    % Le raster reste affiche dans le referentiel Combined, mais ces
    % statistiques suivent la population active dans les boutons
    % GCaMP / Electroporated / Combined.
    raster_info_panel = uipanel( ...
        'Parent',panel_raster, ...
        'Units','normalized', ...
        'Position',[0.790 0.145 0.195 0.735], ...
        'Title','Population info', ...
        'FontSize',9, ...
        'FontWeight','bold', ...
        'BackgroundColor',[0.96 0.96 0.96], ...
        'Tag','panel_raster_population_info');
    setappdata(fig,'panelRasterPopulationInfo',raster_info_panel);
    raster_info_labels = { ...
        'Initial cells', ...
        'Selected cells', ...
        'Excluded cells', ...
        'Selection rate (%)', ...
        'Bad frames (%)'};
    raster_info_tags = { ...
        'txt_raster_info_initial', ...
        'txt_raster_info_selected', ...
        'txt_raster_info_excluded', ...
        'txt_raster_info_rate', ...
        'txt_raster_info_badframes'};
    for info_i = 1:numel(raster_info_labels)
        info_y = 0.82 - (info_i-1)*0.18;
        uicontrol( ...
            'Parent',raster_info_panel, ...
            'Style','text', ...
            'Units','normalized', ...
            'Position',[0.04 info_y 0.66 0.12], ...
            'String',raster_info_labels{info_i}, ...
            'HorizontalAlignment','left', ...
            'BackgroundColor',get(raster_info_panel,'BackgroundColor'), ...
            'FontSize',8.5);
        uicontrol( ...
            'Parent',raster_info_panel, ...
            'Style','text', ...
            'Units','normalized', ...
            'Position',[0.71 info_y 0.25 0.12], ...
            'String','-', ...
            'HorizontalAlignment','right', ...
            'BackgroundColor',[1 1 1], ...
            'FontWeight','bold', ...
            'FontSize',8.5, ...
            'Tag',raster_info_tags{info_i});
    end
    % Aucun champ complet n'est affiche dans le tuner principal.
    % Les films sont disponibles uniquement dans le pop-up selectionne
    % depuis les boutons a etat du panneau de gauche.
    setappdata(fig,'axMeanFull',[]);
    % Image moyenne zoomee de la cellule courante. Cet axe reste
    % TOUJOURS une mean image : aucun film n'est rendu dans le tuner.
    axROI = axes( ...
        'Parent',panel_cell, ...
        'Units','normalized', ...
        'Position',pos_roi, ...
        'Tag','ax_viewer_mean_roi');
    box(axROI,'on');
    axis(axROI,'image');
    title(axROI,'Cellule courante');
    set(axROI,'XTick',[],'YTick',[]);
    if viewer_mode
        setappdata(fig,'axViewerROI',axROI);
    else
        setappdata(fig,'axViewerROI',[]);
    end
    setappdata(fig,'axROI',axROI);
    % Accumuler les traces DF/F dans une figure independante, sans modifier
    % la selection des cellules ni le contenu du tuner.
    % Petit bouton en bas a droite de la trace (sous l'axe X), sans
    % recouvrir les donnees ni l'image ROI situee plus a droite.
    setappdata(fig,'cell_trace_list_figure',[]);
    uicontrol( ...
        'Parent',panel_cell, ...
        'Style','pushbutton', ...
        'String','Ajouter trace à la liste', ...
        'Units','normalized', ...
        'Position',[0.555 0.018 0.180 0.082], ...
        'FontSize',8, ...
        'FontWeight','bold', ...
        'Tag','btn_add_cell_trace_to_list', ...
        'TooltipString', ...
        'Ajouter la trace de la cellule courante sous les precedentes', ...
        'Callback',@(~,~) add_current_cell_trace_to_list(fig));
    % Aucun film comportemental n'est affiche dans le tuner principal.
    setappdata(fig,'axBehavior',[]);
    setappdata(fig,'roi_movie_visible',false);
    % La vue plein champ partage les MEMES frames reg_tif que le film ROI.
    setappdata(fig,'full_movie_visible',false);
    setappdata(fig,'full_movie_hImg',[]);
    setappdata(fig,'full_movie_popup_fig',[]);
    setappdata(fig,'full_movie_popup_ax',[]);
    setappdata(fig,'full_movie_popup_hImg',[]);
    setappdata(fig,'full_movie_popup_cell_id',[]);
    setappdata(fig,'full_movie_popup_roi_ax',[]);
    setappdata(fig,'full_movie_popup_roi_hImg',[]);
    setappdata(fig,'full_movie_popup_roi_cell_id',[]);
    setappdata(fig,'full_movie_popup_roi_image_size',[]);
    setappdata(fig,'full_movie_popup_roi_clim',[]);
    setappdata(fig,'full_movie_popup_behavior_ax',[]);
    setappdata(fig,'full_movie_popup_behavior_hImg',[]);
    setappdata(fig,'full_movie_popup_behavior_clim',[]);
    setappdata(fig,'full_movie_popup_previous_button',[]);
    setappdata(fig,'full_movie_popup_play_button',[]);
    setappdata(fig,'full_movie_popup_next_button',[]);
    setappdata(fig,'full_movie_popup_frame_slider',[]);
    setappdata(fig,'full_movie_popup_frame_label',[]);
    setappdata(fig,'full_movie_popup_frame_listener',[]);
    setappdata(fig,'full_movie_popup_slider_syncing',false);
    setappdata(fig,'full_movie_popup_image_size',[]);
    setappdata(fig,'full_movie_popup_movie_clim',[]);
    % Lecteur TIFF persistant du reg_tif : evite de rouvrir le fichier a
    % chaque frame pendant la lecture sequentielle.
    setappdata(fig,'roi_movie_tiff',[]);
    setappdata(fig,'roi_movie_tiff_file_idx',[]);
    setappdata(fig,'roi_movie_tiff_page_idx',[]);
    setappdata(fig,'roi_movie_data',[]);
    setappdata(fig,'roi_movie_timer',[]);
    setappdata(fig,'roi_movie_playing',false);
    setappdata(fig,'roi_movie_frame',1);
    setappdata(fig,'roi_crop_bounds',[]);
    setappdata(fig,'roi_movie_hImg',[]);
    setappdata(fig,'roi_movie_clim',[]);
    setappdata(fig,'behavior_movie_tiff',[]);
    setappdata(fig,'behavior_movie_fid',[]);
    setappdata(fig,'behavior_movie_timer',[]);
    setappdata(fig,'behavior_movie_playing',false);
    setappdata(fig,'behavior_movie_frame',1);
    setappdata(fig,'behavior_movie_hImg',[]);
    setappdata(fig,'behavior_movie_clim',[]);
    setappdata(fig,'ax1',ax1);
    setappdata(fig,'axF0',axF0);
    setappdata(fig,'axDev',axDev);
    setappdata(fig,'axMotion',axMotion);
    setappdata(fig,'axRaster',axRaster);
    setappdata(fig,'hBadPatch_axRaster',[]);
    setappdata(fig,'hBadPatch_axMotion',[]);
    setappdata(fig,'hStimPatch_ax1',[]);
    setappdata(fig,'hStimPatch_axF0',[]);
    setappdata(fig,'hStimPatch_axDev',[]);
    setappdata(fig,'hStimPatch_axMotion',[]);
    setappdata(fig,'hStimPatch_axRaster',[]);
    setappdata(fig,'hCurrentCellRasterArrow',[]);
    % hRasterCellSlider est deja cree ci-dessus : conserver son handle.
    setappdata(fig,'raster_cell_slider_syncing',false);
    setappdata(fig,'raster_resize_sync_busy',false);
    setappdata(fig,'shared_cursor_drag_active',false);
    setappdata(fig,'shared_cursor_drag_source_ax',[]);
    setappdata(fig,'shared_cursor_old_motion_fcn',[]);
    setappdata(fig,'shared_cursor_old_up_fcn',[]);
    roi_movie_available = ...
        ~isempty(suite2p_path) && ...
        isfolder(fullfile(char(string(suite2p_path)),'reg_tif'));
    behavior_movie_available = ...
        ~isempty(behavior_movie_path) && isfile(behavior_movie_path);
    setappdata(fig,'shared_movie_available', ...
        roi_movie_available || behavior_movie_available);
    % speed_active est binaire et indexe en frames GLOBALES.
    % Memoriser le debut ET la derniere frame de chaque episode.
    speed_active_onset_times = [];
    speed_active_end_times = [];
    if ~isempty(speed_active) && ...
            isvector(speed_active) && ...
            (isnumeric(speed_active) || islogical(speed_active)) && ...
            isscalar(fs_motion) && isfinite(fs_motion) && fs_motion > 0
        active = speed_active(:) > 0 & isfinite(speed_active(:));
        onset_frames = find(active & ~[false; active(1:end-1)]);
        end_frames = find(active & ~[active(2:end); false]);
        speed_active_onset_times = (onset_frames - 1) / fs_motion;
        speed_active_end_times = (end_frames - 1) / fs_motion;
    end
    setappdata(fig,'speed_active_onset_times',speed_active_onset_times);
    setappdata(fig,'speed_active_end_times',speed_active_end_times);
    setappdata(fig,'speed_active_stop_time',[]);
    setappdata(fig,'speed_active_last_onset_time',[]);
    % Un clic/drag suivi de Play arme un unique retour a la position de
    % depart. La navigation par episodes reste disponible au 2e appui.
    setappdata(fig,'manual_movie_seek_pending',false);
    setappdata(fig,'movie_preplay_return_time',[]);
    % La lecture est pilotee par le panneau gauche sous Population.
    % Garder les fleches episodes independantes du choix des films.
    setappdata(fig,'roi_movie_available',roi_movie_available);
    setappdata(fig,'behavior_movie_available',behavior_movie_available);
    update_movie_controls(fig);
    % Clic sur les courbes : deplacer le curseur + la camera sans lecture.
    set(fig,'WindowButtonDownFcn',@(~,~) click_movie_graph(fig));
    %==============================================================
    % OFFSET TEMPOREL EXACT DU PLAN
    %
    % frame 1 du plan p correspond a la frame globale p.
    %==============================================================
    plane_time_offset = ...
        (plane - 1) / ...
        fs_motion;
    %==============================================================
    % MOTION DISPLAY
    %==============================================================
    dev = ...
        deviation(:).';
    if ~isempty(dev)
        t_dev = ...
            plane_time_offset + ...
            (0:numel(dev)-1) / fs_plane;
        plot(axDev,...
            t_dev,...
            dev,...
            'k-',...
            'HitTest','off');
        % Ajuster l'axe Y sur TOUT le signal fini, et non sur les
        % percentiles 2/98 qui tronquaient les excursions de deviation.
        dv = dev(isfinite(dev));
        if ~isempty(dv)
            lo = min(dv);
            hi = max(dv);
            if hi > lo
                pad = 0.10 * (hi - lo);
            else
                % Signal constant : garantir une amplitude non nulle.
                pad = max(1,0.10 * abs(lo));
            end
            ylim(axDev,[lo-pad hi+pad]);
        end
    else
        text( ...
            axDev, ...
            0.5, ...
            0.5, ...
            'deviation vide', ...
            'Units','normalized', ...
            'HorizontalAlignment','center');
    end
    if ~isempty(motion_energy)
        motion_energy = ...
            motion_energy(:).';
        t_motion = (0:numel(motion_energy)-1) / fs_motion;
        plot(axMotion,...
            t_motion,...
            motion_energy,...
            'k-',...
            'HitTest','off');
    else
        text( ...
            axMotion, ...
            0.5, ...
            0.5, ...
            'motion energy vide', ...
            'Units','normalized', ...
            'HorizontalAlignment','center');
    end
    %==============================================================
    % BAD-FRAME SEGMENTS FOR DISPLAY
    %
    % bad_segs is expressed in PLANE frames.
    % Convert once to seconds because all linked X axes are in time.
    %==============================================================
    bad_segs_time = [];
    if ~isempty(bad_segs)
        bad_segs_time = ...
            double(bad_segs);
        bad_segs_time(:,1) = ...
            plane_time_offset + ...
            (bad_segs_time(:,1) - 1) / fs_plane;
        bad_segs_time(:,2) = ...
            plane_time_offset + ...
            bad_segs_time(:,2) / fs_plane;
    end
    setappdata( ...
        fig, ...
        'bad_segs_time', ...
        bad_segs_time);
    %==============================================================
    % STIMULATION PERIODS FOR DISPLAY
    %
    % stim_frames_global uses the GLOBAL frame reference. Consecutive
    % stimulation frames are grouped into yellow time bands spanning all
    % temporal axes. This is display-only and never changes detection.
    %==============================================================
    stim_segs_time = stim_frames_to_time_segments( ...
        stim_frames_global, fs_motion);
    setappdata(fig,'stim_segs_time',stim_segs_time);
    if ~isempty(bad_segs_time)
        hBad1 = ...
            create_badframe_patch( ...
                ax1, ...
                bad_segs_time);
        setappdata(fig,'hBadPatch_ax1',hBad1);
        hBadF0 = ...
            create_badframe_patch( ...
                axF0, ...
                bad_segs_time);
        setappdata(fig,'hBadPatch_axF0',hBadF0);
        hBadDev = ...
            create_badframe_patch( ...
                axDev, ...
                bad_segs_time);
        setappdata(fig,'hBadPatch_axDev',hBadDev);
        % Meme segmentation temporelle que pour DF, F0 et Deviation.
        % Le tracé motion conserve son échelle et reste au-dessus des bandes.
        hBadMotion = ...
            create_badframe_patch( ...
                axMotion, ...
                bad_segs_time);
        setappdata(fig,'hBadPatch_axMotion',hBadMotion);
    end
    % Yellow stimulation bands on every temporal axis, including raster.
    refresh_stim_patches(fig);
    linked_axes = [ax1 axF0 axDev axMotion axRaster];
    setappdata(fig,'time_axis_link',linkprop(linked_axes,'XLim'));
    %==============================================================
    % PEAK COUNTS
    %==============================================================
    if viewer_mode
        n_peaks_all = ...
            zeros(nCells,1);
        %==========================================================
        % Utiliser les données RECONSTRUITES dans le référentiel
        % original de toutes les cellules.
        %==========================================================
        Acttmp2_viewer = ...
            getappdata( ...
                fig, ...
                'Acttmp2_saved');
        Raster_viewer = ...
            getappdata( ...
                fig, ...
                'Raster_saved');
        if iscell(Acttmp2_viewer) && ...
                ~isempty(Acttmp2_viewer)
            for cid = 1:min(nCells,numel(Acttmp2_viewer))
                n_peaks_all(cid) = ...
                    numel( ...
                        Acttmp2_viewer{cid});
            end
        elseif ~isempty(Raster_viewer)
            n_peaks_tmp = ...
                sum( ...
                    logical(Raster_viewer), ...
                    2);
            nCopy = ...
                min( ...
                    nCells, ...
                    numel(n_peaks_tmp));
            n_peaks_all(1:nCopy) = ...
                n_peaks_tmp(1:nCopy);
        end
        setappdata( ...
            fig, ...
            'n_peaks_all', ...
            n_peaks_all);
        setappdata( ...
            fig, ...
            'cutoff_validated', ...
            false);
        setappdata( ...
            fig, ...
            'cutoff_locked', ...
            true);
    else
        recompute_n_peaks_all(fig);
    end
    %==============================================================
    % INITIALISER NAVIGATION
    %==============================================================
    % Appliquer automatiquement le cutoff par défaut
    if ~viewer_mode
        apply_auto_cutoff(fig);
        initial_kept = get_navigation_kept_mask(fig,nCells,false);
        initial_ids = find(initial_kept);
        initialize_peak_raster_sort(fig,initial_ids,[],[],[],false);
        initialize_motion_energy_sort(fig,initial_ids,[],false);
    end
    refresh_selection_order(fig);
    if isappdata(fig,'order_cells')
        order_cells = ...
            getappdata(fig,'order_cells');
        if ~isempty(order_cells)
            update_current_cell(fig,1);
        end
    end
    update_population_window_title(fig);
    % Afficher le raster trie apres cutoff aussi avant confirmation.
    % Les indices d'origine et la selection restent independants du tri.
    refresh_peak_raster(fig);
    % Barre temporelle commune visible d'emblee : aucune lecture lancee.
    % La camera affiche sa premiere frame juste apres l'initialisation.
    update_shared_movie_cursor(fig,getappdata(fig,'shared_movie_time'));
    % Aucun film n'est lu tant que le pop-up n'est pas ouvert.
    drawnow;
    %==============================================================
    % MAXIMISATION PUIS SYNCHRONISATION RASTER
    %==============================================================
    % Construire d'abord toute l'interface a sa taille initiale, puis
    % seulement maximiser la figure. La position du thumb du slider et de
    % la fleche noire est ainsi calculee APRES que Windows/MATLAB a fixe la
    % geometrie finale de l'ecran, et non pendant la transition.
    try
        set(fig,'WindowState','maximized');
    catch
        screen_size = get(groot,'ScreenSize');
        set(fig,'Units','pixels','OuterPosition',screen_size);
    end
    % Vider la file d'evenements de resize. Deux drawnow encadrant une
    % courte pause rendent le calcul robuste au resize asynchrone Windows.
    drawnow;
    pause(0.05);
    drawnow;
    % La fleche et le curseur sont des uicontrols (hors des axes).
    % Recalculer leur position ET l'echelle du curseur apres un zoom Y,
    % un changement d'orientation ou de geometrie des axes. Aucun de ces
    % callbacks ne modifie XLim/YLim ni la cellule selectionnee.
    raster_arrow_listeners = [ ...
        addlistener(axRaster,'YLim','PostSet', ...
            @(~,~) sync_raster_zoom_navigation(fig)), ...
        addlistener(axRaster,'XLim','PostSet', ...
            @(~,~) sync_raster_zoom_navigation(fig)), ...
        addlistener(axRaster,'Position','PostSet', ...
            @(~,~) sync_raster_zoom_navigation(fig)), ...
        addlistener(axRaster,'YDir','PostSet', ...
            @(~,~) sync_raster_zoom_navigation(fig))];
    setappdata(fig,'raster_arrow_listeners',raster_arrow_listeners);
    % Apres chaque redimensionnement (notamment la maximisation),
    % recalculer ENSEMBLE le slider raster et la fleche noire a partir de
    % la geometrie finale des panneaux/axes.
    set(fig,'SizeChangedFcn',@(~,~) sync_raster_navigation_after_resize(fig));
    sync_raster_cell_navigation(fig);
    %==============================================================
    % AUTO-CONFIRM APRES CLEAR OUTPUTS
    %
    % clear_outputs_requested correspond a un vrai reprocessing :
    %   - le cutoff vient d'etre recalcule sur toutes les cellules ;
    %   - les anciennes decisions manuelles compatibles sont restaurees ;
    %   - aucune confirmation utilisateur n'est necessaire.
    %
    % Appeler directement finalize_and_close() plutot que
    % confirm_selection_and_close() afin de ne pas ouvrir la question
    % Keep/Reject recording. Le statut existant est conserve ; s'il est
    % vide, il reste vide.
    %==============================================================
    if auto_confirm_after_processing && ~viewer_mode
        setappdata(fig,'selection_confirmed',true);
        finalize_and_close(fig,synchronous_frames);
    end
    %==============================================================
    % WAIT
    %==============================================================
    % En reprocessing automatique, finalize_and_close a deja construit
    % last_save_outputs : ne pas attendre une interaction utilisateur.
    if ishghandle(fig) && ...
            ~(isappdata(fig,'last_save_outputs') && ...
              ~isempty(getappdata(fig,'last_save_outputs')))
        uiwait(fig);
    end
    %==============================================================
    % COMMENTAIRES DES FIGURES COMPLEMENTAIRES
    %
    % Si une figure est encore ouverte au moment de fermer/confirmer le
    % tuner, recuperer le texte courant meme sans clic explicite sur Save.
    %==============================================================
    if ishghandle(fig)
        commit_open_metric_comment(fig);
        if isappdata(fig,'metric_comments')
            metric_comments_out = normalize_metric_comments( ...
                getappdata(fig,'metric_comments'));
        end
        if isappdata(fig,'metric_comments_modified')
            metric_comments_modified = normalize_metric_comment_flags( ...
                getappdata(fig,'metric_comments_modified'));
        end
    end
    %==============================================================
    % MODIFICATION DU COMMENTAIRE
    %
    % Indépendante de selection_modified.
    %==============================================================
    comment_modified = ...
        ishghandle(fig) && ...
        isappdata(fig,'comment_modified') && ...
        getappdata(fig,'comment_modified');
    %==============================================================
    % SELECTED SIGNAL
    %==============================================================
    if ishghandle(fig) && ...
            isappdata(fig,'selected_signal')
        selected_signal = ...
            char( ...
                string( ...
                    getappdata(fig,'selected_signal')));
    end
    has_new_outputs = false;
    %==============================================================
    % OUTPUTS
    %
    % has_new_outputs concerne UNIQUEMENT les données de détection /
    % sélection.
    %
    % Une modification du commentaire est renvoyée dans
    % selection_summary mais ne met PAS has_new_outputs à true.
    %==============================================================
    if ishghandle(fig) && ...
            isappdata(fig,'last_save_outputs')
        out = ...
            getappdata(fig,'last_save_outputs');
        % Une vraie sélection a été sauvegardée.
        has_new_outputs = true;
        valid_cells = ...
            out.valid_cells;
        DF_raw = ...
            out.DF_raw;
        DF_sg = ...
            out.DF_sg;
        F0 = ...
            out.F0;
        noise_est = ...
            out.noise_est;
        Raster = ...
            out.Raster;
        Acttmp2 = ...
            out.Acttmp2;
        MAct = ...
            out.MAct;
        thresholds = ...
            out.thresholds;
        isort1_plane = out.isort1_plane;
        isort2_plane = out.isort2_plane;
        Sm_plane = out.Sm_plane;
        isort_motion_plane = out.isort_motion_plane;
        % Les paramètres modifiés dans l'interface doivent eux aussi
        % être renvoyés à run_gcamp_peak_detection.
        if isfield(out,'opts') && ...
                ~isempty(out.opts)
            opts = ...
                out.opts;
        end
        if isfield(out,'summary') && ...
                ~isempty(out.summary)
            selection_summary = ...
                out.summary;
        else
            selection_summary = ...
                struct();
        end
    else
        %==========================================================
        % AUCUNE MODIFICATION DE SÉLECTION
        %
        % Important :
        % on ne crée PAS de nouveaux outputs de détection.
        %
        % Mais on conserve quand même selection_summary pour pouvoir
        % renvoyer un éventuel nouveau commentaire.
        %==========================================================
        has_new_outputs = ...
            false;
        if viewer_mode
            % Ne pas utiliser F pour dimensionner une sortie Viewer.
            Raster = ...
                false( ...
                    nCells, ...
                    size(DF_sg,2));
        else
            Raster = ...
                false(size(F));
        end
        Acttmp2 = ...
            repmat( ...
                {[]}, ...
                nCells, ...
                1);
        MAct = [];
        thresholds = ...
            nan(nCells,1);
        valid_cells = [];
        DF_sg = [];
        DF_raw = [];
        F0 = [];
        noise_est = [];
        %==========================================================
        % Reprendre le summary déjà sauvegardé
        %==========================================================
        if isstruct(selection_summary_saved)
            selection_summary = ...
                selection_summary_saved;
        else
            selection_summary = ...
                struct();
        end
        %==========================================================
        % Remplacer uniquement le commentaire
        %==========================================================
        if ishghandle(fig) && ...
                isappdata(fig,'comment')
            selection_summary.comment = ...
                getappdata(fig,'comment');
        end
    end
    % Le summary retourné reste strictement minimal.
    [selection_summary, ~] = ...
        normalize_selection_summary(selection_summary,nCells);
    % Métadonnées UI renvoyées séparément du selection_summary.
    committed = (isappdata(fig,'selection_confirmed') && ...
        getappdata(fig,'selection_confirmed')) || ...
        (isappdata(fig,'recording_keep_metadata_commit') && ...
        getappdata(fig,'recording_keep_metadata_commit'));
    recording_keep_out = ...
        normalize_recording_keep(getappdata(fig,'recording_keep'));
    if committed
        recording_keep_modified = ...
            ~isequal(getappdata(fig,'recording_keep_initial'),recording_keep_out);
    else
        recording_keep_modified = false;
    end
    if ishghandle(fig) && isappdata(fig,'metrics_results_figure')
        hMetrics = getappdata(fig,'metrics_results_figure');
        if ~isempty(hMetrics) && isgraphics(hMetrics,'figure')
            close_tuner_metrics_figure(fig,hMetrics);
        end
    end
    if ishghandle(fig) && isappdata(fig,'psth_figure')
        hPSTH = getappdata(fig,'psth_figure');
        if ~isempty(hPSTH) && isgraphics(hPSTH,'figure')
            close_tuner_psth_figure(fig,hPSTH);
        end
    end
    close_full_movie_popup(fig,[]);
    close_roi_movie_reader(fig);
    if ishghandle(fig)
        delete(fig);
    end
end
%% ===================== POPULATION =====================
function indices = ...
        normalize_electroporated_indices( ...
            indices, ...
            nCells)
    if nargin < 2 || ...
            isempty(nCells) || ...
            ~isfinite(nCells)
        nCells = 0;
    end
    if isempty(indices)
        indices = ...
            zeros(0,1);
        return;
    end
    indices = ...
        round( ...
            double(indices(:)));
    indices = ...
        indices( ...
            isfinite(indices) & ...
            indices >= 1 & ...
            indices <= nCells);
    indices = ...
        unique( ...
            indices, ...
            'stable');
end
function indices = ...
        get_active_population_indices( ...
            fig, ...
            nCells)
    all_indices = ...
        (1:nCells).';
    selected_signal = ...
        'combined';
    if isappdata(fig,'selected_signal')
        selected_signal = ...
            lower( ...
                char( ...
                    string( ...
                        getappdata( ...
                            fig, ...
                            'selected_signal'))));
    end
    electroporated_indices = [];
    if isappdata(fig,'electroporated_indices')
        electroporated_indices = ...
            getappdata( ...
                fig, ...
                'electroporated_indices');
    end
    electroporated_indices = ...
        normalize_electroporated_indices( ...
            electroporated_indices, ...
            nCells);
    switch selected_signal
        case 'combined'
            indices = ...
                all_indices;
        case 'electroporated'
            indices = ...
                electroporated_indices;
        case 'gcamp'
            indices = ...
                setdiff( ...
                    all_indices, ...
                    electroporated_indices, ...
                    'stable');
        otherwise
            indices = ...
                all_indices;
    end
end
function select_population_toggle( ...
        fig, ...
        src, ...
        selected_signal)
    if ~ishghandle(fig)
        return;
    end
    % Impossible d'avoir zéro bouton de population sélectionné.
    if get(src,'Value') == 0
        set(src,'Value',1);
        return;
    end
    tags = { ...
        'cb_population_gcamp', ...
        'cb_population_electroporated', ...
        'cb_population_combined'};
    for k = 1:numel(tags)
        h = ...
            findobj( ...
                fig, ...
                'Tag', ...
                tags{k});
        if isempty(h)
            continue;
        end
        if h ~= src
            set( ...
                h, ...
                'Value', ...
                0);
        end
    end
    %==========================================================
    % SEULEMENT changement d'affichage.
    %
    % manual_status et cutoff_status NE SONT PAS touchés.
    %
    % C'est ce qui assure la propagation :
    %
    % combined <-> GCaMP <-> Electroporated
    %==========================================================
    setappdata( ...
        fig, ...
        'selected_signal', ...
        selected_signal);
    update_population_action_buttons(fig);
    update_population_window_title(fig);
    % Le filtre change uniquement la navigation/trace individuelle.
    % Le raster reste dans le referentiel Combined (IDs originaux).
    refresh_selection_order(fig);
    refresh_peak_raster(fig);
    % Si le popup est deja ouvert, rafraichir les contours sans relire le TIFF.
    refresh_full_movie_popup_outlines(fig);
    drawnow;
end
function toggle_show_rejected_cells(fig,src)
    % Simple filtre d'affichage. Ne jamais modifier manual_status,
    % cutoff_status, valid_cells_saved ou les resultats sauvegardes.
    if isempty(fig) || ~ishghandle(fig)
        return;
    end
    setappdata(fig,'show_rejected_cells',logical(get(src,'Value')));
    refresh_selection_order(fig);
    % Show rejected cells s'applique a tout Combined et non au filtre
    % GCaMP/Electroporated actif dans la navigation.
    refresh_peak_raster(fig);
end
function select_navigation_sort(fig,src,mode)
    % Choix d'affichage exclusivement : ni retraitement, ni sauvegarde.
    % Un seul des trois boutons de tri reste sélectionné.
    if isempty(fig) || ~ishghandle(fig)
        return;
    end
    if get(src,'Value') == 0
        set(src,'Value',1);
        return;
    end
    tags = { ...
        'cb_navigation_quality', ...
        'cb_navigation_similarity', ...
        'cb_navigation_motion'};
    for kk = 1:numel(tags)
        h = findobj(fig,'Tag',tags{kk});
        if ~isempty(h) && isgraphics(h) && ~isequal(h,src)
            set(h,'Value',0);
        end
    end
    setappdata(fig,'navigation_sort_mode',mode);
    % Garder la meme cellule lorsque son nouveau rang existe encore.
    % Similarite et motion utilisent uniquement les permutations en cache.
    refresh_selection_order(fig);
    refresh_peak_raster(fig);
end
function update_population_window_title(fig)
    selected_signal = ...
        'combined';
    if isappdata(fig,'selected_signal')
        selected_signal = ...
            char( ...
                string( ...
                    getappdata( ...
                        fig, ...
                        'selected_signal')));
    end
    title_parts = {};
    if isappdata(fig,'viewer_mode') && ...
            getappdata(fig,'viewer_mode')
        title_parts{end+1} = '[VIEWER MODE]';
    end
    title_parts{end+1} = ...
        upper(selected_signal);
    if isappdata(fig,'type')
        value = ...
            getappdata(fig,'type');
        if ~isempty(value)
            title_parts{end+1} = ...
                char(string(value));
        end
    end
    if isappdata(fig,'line')
        value = ...
            getappdata(fig,'line');
        if ~isempty(value)
            title_parts{end+1} = ...
                char(string(value));
        end
    end
    if isappdata(fig,'animal')
        value = ...
            getappdata(fig,'animal');
        if ~isempty(value)
            title_parts{end+1} = ...
                char(string(value));
        end
    end
    if isappdata(fig,'date')
        value = ...
            getappdata(fig,'date');
        if ~isempty(value)
            title_parts{end+1} = ...
                char(string(value));
        end
    end
    if isappdata(fig,'age')
        value = ...
            getappdata(fig,'age');
        if ~isempty(value)
            title_parts{end+1} = ...
                char(string(value));
        end
    end
    if isappdata(fig,'plane')
        value = ...
            getappdata(fig,'plane');
        if ~isempty(value) && ...
                isnumeric(value) && ...
                isfinite(value(1))
            title_parts{end+1} = ...
                sprintf( ...
                    'Plane %d', ...
                    round(value(1)) - 1);
        end
    end
    header_text = ...
        strjoin( ...
            title_parts, ...
            ' | ');
    % La barre native de la figure reste volontairement sobre. Les
    % identifiants de l'enregistrement sont affiches au-dessus du raster.
    set(fig,'Name','Peak detection tuner');
    if isappdata(fig,'hViewerHeader')
        hHeader = getappdata(fig,'hViewerHeader');
        if ~isempty(hHeader) && isgraphics(hHeader)
            set(hHeader,'String',header_text);
        end
    end
    update_header_comment(fig);
end
function update_header_comment(fig)
    % Le bandeau montre SEULEMENT le commentaire de recap_all.
    % Une modification du commentaire de detection ne le touche jamais.
    if ~ishghandle(fig) || ~isappdata(fig,'hHeaderComment')
        return;
    end
    hComment = getappdata(fig,'hHeaderComment');
    if isempty(hComment) || ~isgraphics(hComment)
        return;
    end
    comment_text = '';
    if isappdata(fig,'recap_comment')
        comment_text = getappdata(fig,'recap_comment');
    end
    if iscell(comment_text)
        comment_text = strjoin(cellstr(string(comment_text)),newline);
    elseif isstring(comment_text)
        comment_text = char(join(comment_text,newline));
    end
    if isempty(comment_text) || isempty(strtrim(comment_text))
        comment_text = 'Aucun commentaire recap associe au TSeries';
    end
    set(hComment,'String',comment_text);
end
function value = on_off(tf)
    if tf
        value = 'on';
    else
        value = 'off';
    end
end
function effective_status = ...
        get_effective_cell_status(fig)
    manual_status = [];
    cutoff_status = [];
    if isappdata(fig,'manual_status')
        manual_status = ...
            getappdata( ...
                fig, ...
                'manual_status');
    end
    if isappdata(fig,'cutoff_status')
        cutoff_status = ...
            getappdata( ...
                fig, ...
                'cutoff_status');
    end
    nCells = ...
        max( ...
            numel(manual_status), ...
            numel(cutoff_status));
    if nCells == 0
        effective_status = ...
            zeros(0,1);
        return;
    end
    if numel(manual_status) ~= nCells
        manual_status = ...
            zeros(nCells,1);
    end
    if numel(cutoff_status) ~= nCells
        cutoff_status = ...
            zeros(nCells,1);
    end
    % Cutoff par défaut
    effective_status = ...
        cutoff_status(:);
    % Décision manuelle PRIORITAIRE
    manual_defined = ...
        manual_status ~= 0;
    effective_status(manual_defined) = ...
        manual_status(manual_defined);
end
%% ===================== DETECTION PIPELINE =====================
function opts = convert_opts_ms_to_frames(opts, fs_plane)
    if nargin < 2 || isempty(fs_plane) || ~isfinite(fs_plane) || fs_plane <= 0
        error('convert_opts_ms_to_frames: fs_plane invalide.');
    end
    opts.window_size  = max(1, round(opts.window_size_s * fs_plane));
    opts.refrac_fr    = max(1, round(opts.refrac_ms * fs_plane / 1000));
    % SavGol maintenant normalisé au framerate par plan
    sg = round(opts.savgol_win_ms * fs_plane / 1000);
    % doit être impair et suffisamment grand pour le polynôme
    sg = max(opts.savgol_poly + 2, sg);
    if mod(sg,2) == 0
        sg = sg + 1;
    end
    opts.savgol_win = sg;
end
function F = get_tuner_raw_fluorescence(fig)
    F = getappdata(fig,'F_raw');
    if isa(F,'function_handle')
        F = F();
        setappdata(fig,'F_raw',F);
    end
end
function opts = run_tuner_cascade(DF_raw, fs_plane, bad_segs, opts)
    validateattributes(fs_plane,{'numeric'},{'scalar','real','finite','positive'});
    bad_mask = make_bad_mask_from_segments(bad_segs,size(DF_raw,2));
    folder = fullfile(fileparts(mfilename('fullpath')),'cascade');
    original_path = path;
    restore_path = onCleanup(@() path(original_path));
    addpath(folder);
    source = [tempname '.mat'];
    target = [tempname '.mat'];
    cleanup = onCleanup(@() delete_tuner_inputs(source,target));
    save(source,'DF_raw','fs_plane','bad_mask','-v7');
    [status,msg] = cascade_commande(opts,fullfile(folder,'cascade_tuner.py'),source,target);
    if status ~= 0, error('CascadeTorch failed: %s',msg); end
    result = load(target);
    opts.cascade_counts = result.counts;
    opts.cascade_noise_levels = result.noise_levels(:);
    opts.cascade_model = strtrim(result.model);
    opts.cascade_model_Hz = result.model_rate;
    opts.cascade_input_Hz = fs_plane;
end
function delete_tuner_inputs(source,target)
    if isfile(source), delete(source); end
    if isfile(target), delete(target); end
end
function DF_sg = savgol_transform(DF, opts)
    sg_win  = opts.savgol_win;
    sg_poly = opts.savgol_poly;
    [NCell, Nz] = size(DF);
    DF_sg = nan(NCell, Nz);
    sgN = max(sg_poly + 2, round(sg_win));
    if mod(sgN,2) == 0
        sgN = sgN + 1;
    end
    if sgN > Nz
        sgN = Nz - (mod(Nz,2) == 0);
    end
    if sgN <= sg_poly
        sgN = sg_poly + 2;
        if mod(sgN,2) == 0
            sgN = sgN + 1;
        end
        if sgN > Nz
            sgN = Nz - (mod(Nz,2) == 0);
        end
    end
    for n = 1:NCell
        sig = DF(n,:);
        if sum(isfinite(sig)) >= sgN
            try
                DF_sg(n,:) = sgolayfilt(sig, sg_poly, sgN);
            catch
                DF_sg(n,:) = sig;
            end
        end
    end
end
function out = detect_peaks_cell_core(x, sigma, opts, bad_segs, cid)
    if nargin < 4
        bad_segs = [];
    end
    out = struct( ...
        'threshold', NaN, ...
        'bad_mask', [], ...
        'locs_raw', []);
    if strcmp(opts.detection_mode,'deconvolution')
        out.locs_raw = find(opts.cascade_counts(cid,:));
        out.locs_raw = out.locs_raw(:);
        return;
    end
    if isempty(x)
        return;
    end
    x = x(:);
    Nx = numel(x);
    if all(~isfinite(x))
        return;
    end
    bad_mask = make_bad_mask_from_segments(bad_segs, Nx);
    out.bad_mask = bad_mask;
    %seuil_detection = 2.33 * sigma;
    seuil_detection= 3.09 * sigma ;
    if ~isfinite(seuil_detection) || seuil_detection <= 0
        seuil_detection = 0;
    end
    out.threshold = seuil_detection;
    prom = seuil_detection * opts.prominence_factor;
    if ~isfinite(prom) || prom < 0
        prom = 0;
    end
    valid_mask = isfinite(x) & ~bad_mask;
    if ~any(valid_mask)
        return;
    end
    if max(x(valid_mask)) <= seuil_detection
        return;
    end
    % Découpe en segments continus valides
    d = diff([false; valid_mask; false]);
    seg_start = find(d == 1);
    seg_end   = find(d == -1) - 1;
    locs_all = [];
    for s = 1:numel(seg_start)
        idx = seg_start(s):seg_end(s);
        x_seg = x(idx);
        if numel(x_seg) < 3
            continue;
        end
        if max(x_seg) <= seuil_detection
            continue;
        end
        mpd = max(1, round(opts.refrac_fr));
        warnState = warning('off','signal:findpeaks:largeMinPeakHeight');
        try
            max_signal = max(x_seg, [], 'omitnan');
            if isempty(max_signal) || ...
               ~isfinite(max_signal) || ...
               max_signal <= seuil_detection
                locs_seg = [];
            else
                [~, locs_seg] = findpeaks(x_seg, ...
                    'MinPeakHeight', seuil_detection, ...
                    'MinPeakProminence', prom, ...
                    'MinPeakDistance', mpd);
            end
        catch
            locs_seg = [];
        end
        warning(warnState);
        if ~isempty(locs_seg)
            locs_all = [locs_all; idx(locs_seg(:))']; %#ok<AGROW>
        end
    end
    if isempty(locs_all)
        return;
    end
    locs_all = unique(locs_all(:));
    locs_all = locs_all(locs_all >= 1 & locs_all <= Nx);
    locs_all = locs_all(~bad_mask(locs_all));
    out.locs_raw = locs_all;
end
function [A, SNR, score, cells_sorted_by_quality, quality_min, quality_max, quality_thr0] = ...
    compute_snr_quality(DF, noise_est, opts, bad_segs)
    if nargin < 3 || isempty(opts)
        error('compute_snr_quality requires DF, noise_est, and opts.');
    end
    if nargin < 4
        bad_segs = [];
    end
    if isempty(DF) || ndims(DF) ~= 2
        error('DF must be a 2D matrix [NCell x Nz].');
    end
    [NCell, ~] = size(DF);
    quality_min  = double(1);
    quality_max  = double(NCell);
    quality_thr0 = double(max(1, round(0.5 * NCell)));
    if strcmp(opts.detection_mode,'deconvolution')
        A = nan(NCell,1);
        SNR = nan(NCell,1);
        if isfield(opts,'cascade_noise_levels') && numel(opts.cascade_noise_levels)==NCell
            noise = opts.cascade_noise_levels(:);
        else
            % Anciennes sauvegardes : formule de cascade2p.utils.calculate_noise_levels.
            bad = make_bad_mask_from_segments(bad_segs,size(DF,2));
            noise = nan(NCell,1);
            for cid = 1:NCell
                trace = double(DF(cid,:));
                trace(bad(:).' | ~isfinite(trace)) = NaN;
                noise(cid) = 100 * median(abs(diff(trace)),'omitnan') / sqrt(opts.cascade_input_Hz);
            end
        end
        score = -double(noise);
        [~,cells_sorted_by_quality] = sort(score,'ascend','MissingPlacement','first');
        return;
    end
    noise_est = noise_est(:);
    if numel(noise_est) ~= NCell
        error('noise_est must have one value per cell (%d expected).', NCell);
    end
    noise_est(~isfinite(noise_est) | noise_est <= 0) = eps;
    A     = zeros(NCell,1);
    SNR   = zeros(NCell,1);
    score = zeros(NCell,1);
    for cid = 1:NCell
        x_detect = DF(cid,:).';
        sigma = noise_est(cid);
        if isempty(x_detect) || all(~isfinite(x_detect))
            continue;
        end
        out = detect_peaks_cell_core(x_detect, sigma, opts, bad_segs, cid);
        if isempty(out.locs_raw)
            continue;
        end
        peak_vals = x_detect(out.locs_raw);
        peak_vals = peak_vals(isfinite(peak_vals));
        if isempty(peak_vals)
            continue;
        end
        A(cid) = median(peak_vals);
        if ~isfinite(A(cid)) || A(cid) < 0
            A(cid) = 0;
        end
        SNR(cid) = A(cid) / sigma;
        if ~isfinite(SNR(cid)) || SNR(cid) < 0
            SNR(cid) = 0;
        end
        n_peaks = numel(out.locs_raw);        
        score(cid) = SNR(cid) .* log1p(n_peaks);
        if ~isfinite(score(cid)) || score(cid) < 0
            score(cid) = 0;
        end
    end
    [~, cells_sorted_by_quality] = sort(score, 'ascend');
    cells_sorted_by_quality = cells_sorted_by_quality(:);
end
function noise_est = estimate_noise(DF)
    [NCell, ~] = size(DF);
    noise_est = nan(NCell, 1);
    for n = 1:NCell
        d = diff(DF(n,:));
        d = d(isfinite(d));
        if ~isempty(d)
            ne = 1.4826 * mad(d, 1) / sqrt(2);
        else
            ne = NaN;
        end
        if ~isfinite(ne) || ne <= 0
            ne = std(DF(n,:), 'omitnan');
        end
        if ~isfinite(ne) || ne <= 0
            ne = eps;
        end
        noise_est(n) = ne;
    end
end
function bad_mask = make_bad_mask_from_segments(bad_segs, Nx)
    bad_mask = false(Nx,1);
    if isempty(bad_segs) || Nx <= 0
        return;
    end
    bad_segs = double(bad_segs);
    if isvector(bad_segs) && numel(bad_segs) == 2
        bad_segs = reshape(bad_segs,1,2);
    end
    if size(bad_segs,2) < 2
        error( ...
            'peak_detection_tuner:InvalidBadSegments', ...
            'bad_segs doit etre une matrice Nx2 [debut fin].');
    end
    bad_segs = bad_segs(:,1:2);
    for k = 1:size(bad_segs,1)
        a = bad_segs(k,1);
        b = bad_segs(k,2);
        if ~isfinite(a) || ~isfinite(b)
            continue;
        end
        a = round(a);
        b = round(b);
        if a > b
            tmp = a;
            a = b;
            b = tmp;
        end
        a = max(1,a);
        b = min(Nx,b);
        if a <= b
            bad_mask(a:b) = true;
        end
    end
end
%% ===================== PEAK DETECTION AND SAVE =====================
function auto_detect_and_add(fig)
    if ~isappdata(fig,'DF_sg') || ~isappdata(fig,'cell_id')
        return;
    end
    DF  = getappdata(fig,'DF_sg');
    cid = getappdata(fig,'cell_id');
    if isempty(cid) || ~isscalar(cid) || ~isfinite(cid)
        return;
    end
    cid = round(cid);
    if cid < 1 || cid > size(DF,1)
        return;
    end
    viewer_mode = isappdata(fig,'viewer_mode') && getappdata(fig,'viewer_mode');
    % =====================================================
    % VIEWER MODE NON MODIFIE : pics/seuils sauvegardés
    %
    % Dès qu'un paramètre de détection est modifié, le Viewer
    % utilise la détection active avec les paramètres courants.
    % =====================================================
    viewer_params_modified = ...
        viewer_mode && ...
        isappdata(fig,'detection_params_modified') && ...
        getappdata(fig,'detection_params_modified');
    if viewer_mode && ~viewer_params_modified
        auto_peaks = [];
        seuil = NaN;
        if isappdata(fig,'Acttmp2_saved')
            Acttmp2_saved = getappdata(fig,'Acttmp2_saved');
            if iscell(Acttmp2_saved) && cid <= numel(Acttmp2_saved)
                auto_peaks = Acttmp2_saved{cid};
            end
        end
        if isempty(auto_peaks) && isappdata(fig,'Raster_saved')
            Raster_saved = getappdata(fig,'Raster_saved');
            if ~isempty(Raster_saved) && cid <= size(Raster_saved,1)
                auto_peaks = find(Raster_saved(cid,:));
            end
        end
        if isappdata(fig,'thresholds_saved')
            thresholds_saved = getappdata(fig,'thresholds_saved');
            if ~isempty(thresholds_saved) && cid <= numel(thresholds_saved)
                seuil = thresholds_saved(cid);
            end
        end
        setappdata(fig,'auto_peaks', auto_peaks);
        setappdata(fig,'seuil_detection_last', seuil);
        refresh_data(fig);
        return;
    end
    % =====================================================
    % MODE NORMAL : détection active
    % =====================================================
    if ~isappdata(fig,'opts') || ~isappdata(fig,'noise_est')
        return;
    end
    opts      = getappdata(fig,'opts');
    noise_est = getappdata(fig,'noise_est');
    if isappdata(fig,'bad_segs')
        bad_segs = getappdata(fig,'bad_segs');
    else
        bad_segs = [];
    end
    x = DF(cid,:).';
    sigma = noise_est(cid);
    if ~isfinite(sigma) || sigma <= 0
        sigma = std(x,'omitnan');
    end
    if ~isfinite(sigma) || sigma <= 0
        sigma = eps;
    end
    out = detect_peaks_cell_core(x, sigma, opts, bad_segs, cid);
    setappdata(fig,'auto_peaks', out.locs_raw);
    setappdata(fig,'seuil_detection_last', out.threshold);
    refresh_data(fig);
end
function recompute_n_peaks_all(fig)
    DF     = getappdata(fig,'DF_sg');
    noise_est = getappdata(fig,'noise_est');
    opts      = getappdata(fig,'opts');
    nCells = size(DF,1);
    nFrames = size(DF,2);
    n_peaks_all = zeros(nCells,1);
    raster_all = false(nCells,nFrames);
    peaks_all = cell(nCells,1);
    thresholds_all = nan(nCells,1);
    if isappdata(fig,'bad_segs')
        bad_segs = getappdata(fig,'bad_segs');
    else
        bad_segs = [];
    end
    for cid = 1:nCells
        x = DF(cid,:).';
        sigma = noise_est(cid);
        if ~isfinite(sigma) || sigma <= 0
            sigma = std(x,'omitnan');
        end
        if ~isfinite(sigma) || sigma <= 0
            sigma = eps;
        end
        out = detect_peaks_cell_core(x, sigma, opts, bad_segs, cid);
        peaks_all{cid} = out.locs_raw;
        thresholds_all(cid) = out.threshold;
        n_peaks_all(cid) = numel(out.locs_raw);
        if ~isempty(out.locs_raw)
            raster_all(cid,out.locs_raw) = true;
        end
    end
    % Apercu uniquement : aucun fichier MAT n'est modifie avant confirmer.
    setappdata(fig,'n_peaks_all',n_peaks_all);
    setappdata(fig,'Raster_saved',raster_all);
    setappdata(fig,'Acttmp2_saved',peaks_all);
    setappdata(fig,'thresholds_saved',thresholds_all);
end
function [invalid_cells, valid_cells, DF, F0, noise_est, ...
          Raster, Acttmp2, MAct, thresholds, opts, summary] = ...
    save_peak_matrix(fig, synchronous_frames)
    DF = ...
        getappdata(fig,'DF_sg');
    F0 = ...
        getappdata(fig,'F0');
    opts = ...
        getappdata(fig,'opts');
    noise_est = ...
        getappdata(fig,'noise_est');
    if isappdata(fig,'bad_segs')
        bad_segs = ...
            getappdata(fig,'bad_segs');
    else
        bad_segs = [];
    end
    nCells = ...
        size(DF,1);
    Nz = ...
        size(DF,2);
    %==============================================================
    % ETAT GLOBAL DE SELECTION = SOURCE UNIQUE DE VERITE
    %
    % cutoff_status : decision automatique
    % manual_status : correction humaine prioritaire
    % effective_status : combinaison finale des deux
    %
    % IMPORTANT : il n'existe plus de second filtre "au moins un pic"
    % au moment de construire valid_cells. Le nombre de pics intervient
    % deja dans le cutoff automatique via min_n_peaks_cutoff.
    %==============================================================
    manual_status = ...
        getappdata( ...
            fig, ...
            'manual_status');
    cutoff_status = ...
        getappdata( ...
            fig, ...
            'cutoff_status');
    effective_status = ...
        get_effective_cell_status(fig);
    effective_status = ...
        effective_status(:);
    if numel(effective_status) ~= nCells
        error( ...
            'peak_detection_tuner:EffectiveStatusSizeMismatch', ...
            ['effective_status contient %d cellules ; ' ...
             'DF en contient %d.'], ...
            numel(effective_status), ...
            nCells);
    end
    %==============================================================
    % VALID CELLS
    %
    % +1 = conservee
    %  0 = non evaluee -> non valide
    % -1 = exclue
    %==============================================================
    valid_cells = ...
        find(effective_status == +1);
    valid_cells = ...
        valid_cells(:);
    invalid_cells = ...
        effective_status ~= +1;
    %==============================================================
    % MATRICES DE DETECTION COMPLETES
    %
    % Raster / Acttmp2 / thresholds sont calcules pour TOUTES les cellules
    % du plan, y compris les cellules rejetees.
    %
    % La selection finale reste entierement definie par effective_status :
    % ce calcul des pics ne peut ni ajouter ni retirer une valid_cell.
    %==============================================================
    Raster_all = ...
        false(nCells,Nz);
    Acttmp2_all = ...
        cell(nCells,1);
    thresholds_all = ...
        nan(nCells,1);
    for cid = 1:nCells
        x = ...
            DF(cid,:).';
        if isempty(x) || ...
                all(~isfinite(x))
            continue;
        end
        sigma = ...
            noise_est(cid);
        if ~isfinite(sigma) || ...
                sigma <= 0
            sigma = ...
                std( ...
                    x, ...
                    'omitnan');
        end
        if ~isfinite(sigma) || ...
                sigma <= 0
            sigma = eps;
        end
        out = ...
            detect_peaks_cell_core( ...
                x, ...
                sigma, ...
                opts, ...
                bad_segs, cid);
        Acttmp2_all{cid} = ...
            out.locs_raw;
        thresholds_all(cid) = ...
            out.threshold;
        if ~isempty(out.locs_raw)
            Raster_all( ...
                cid, ...
                out.locs_raw) = ...
                true;
        end
    end
    %==============================================================
    % OUTPUT MATRICES
    %
    % IMPORTANT :
    % les traces renvoyees restent dans le referentiel ORIGINAL de F.
    % Elles seront sauvegardees telles quelles dans results_*.mat.
    % Le filtrage aux valid_cells est effectue ensuite par le caller,
    % uniquement pour data.
    %==============================================================
    Raster = ...
        Raster_all;
    Acttmp2 = ...
        Acttmp2_all;
    thresholds = ...
        thresholds_all;
    Raster_kept = ...
        Raster_all(valid_cells,:);
    %==============================================================
    % MAct
    %==============================================================
    if Nz > synchronous_frames
        MAct = ...
            zeros( ...
                1, ...
                Nz - synchronous_frames);
        for i = 1:(Nz - synchronous_frames)
            MAct(i) = ...
                sum( ...
                    max( ...
                        Raster_kept(:, ...
                            i:i+synchronous_frames), ...
                        [], ...
                        2));
        end
    else
        MAct = ...
            zeros(1,0);
    end
    %==============================================================
    % SELECTION SUMMARY MINIMAL
    %==============================================================
    summary = struct();
    summary.manual_status = manual_status(:);
    summary.cutoff_status = cutoff_status(:);
    summary.effective_status = effective_status(:);
    if isappdata(fig,'comment')
        summary.comment = getappdata(fig,'comment');
    else
        summary.comment = '';
    end
end
%% ===================== NAVIGATION AND CUTOFF =====================
function update_current_cell(fig, idx_slider)
    % Un changement direct annule toute ancienne selection differee.
    stop_cell_navigation_timer(fig);
    setappdata(fig,'cell_navigation_pending_kind','');
    setappdata(fig,'cell_navigation_pending_value',[]);
    if ~isappdata(fig,'order_cells')
        return;
    end
    order_cells = getappdata(fig,'order_cells');
    if isempty(order_cells)
        return;
    end
    %==============================================================
    % CHANGEMENT DE CELLULE : ARRETER LE FILM PRECEDENT
    %==============================================================
    idx = round(idx_slider);
    idx = max(1, min(numel(order_cells), idx));
    cid = order_cells(idx);
    % Ne pas recharger le film et recalculer les traces de la meme cellule.
    if isappdata(fig,'cell_id') && isequal(getappdata(fig,'cell_id'),cid) && ...
            isappdata(fig,'current_rank') && ...
            isequal(getappdata(fig,'current_rank'),idx)
        sync_raster_cell_navigation(fig);
        return;
    end
    % Nouvelle cellule : pendant toute la mise a jour du tuner principal,
    % NE PAS propager les XLim/YLim temporaires vers les rasters des figures
    % complementaires. refresh_data()/auto_detect_and_add() peuvent en effet
    % remettre transitoirement le raster principal sur toute l'acquisition.
    % Les figures complementaires doivent conserver leur raster statique et
    % leur crop d'analyse pendant un simple changement de cellule.
    setappdata(fig,'suspend_metrics_raster_view_sync',true);
    cleanup_metrics_raster_sync = onCleanup(@() setappdata_if_valid( ...
        fig,'suspend_metrics_raster_view_sync',false)); %#ok<NASGU>

    % Nouvelle cellule : stopper la lecture et restaurer les deux meanImg.
    pause_behavior_movie(fig);
    reset_roi_movie_display(fig);
    % Le point de retour appartient a la navigation temporelle de la
    % cellule precedente : ne pas le reutiliser sur la suivante.
    setappdata(fig,'manual_movie_seek_pending',false);
    setappdata(fig,'movie_preplay_return_time',[]);
    setappdata(fig,'current_rank', idx);
    setappdata(fig,'nav_rank', idx);
    setappdata(fig,'cell_id', cid);
    sldr = findobj(fig,'Tag','sldr_nav_cell');
    if ~isempty(sldr) && isgraphics(sldr)
        set(sldr,'Min',1,'Max',numel(order_cells),'Value',idx);
        step = 1/max(1,numel(order_cells)-1);
        set(sldr,'SliderStep',[step min(1,10*step)]);
    end
    lbl = findobj(fig,'Tag','lbl_nav_cell');
    if ~isempty(lbl)
        lbl.String = sprintf('Navigation cellule\n(%d / %d)', idx, numel(order_cells));
    end
    update_navigation_identification(fig);
    setappdata(fig,'autotervals', []);
    if isappdata(fig,'seuil_detection_last')
        rmappdata(fig,'seuil_detection_last');
    end
    % refresh_data() fixe normalement de nouvelles XLim pour la trace et
    % F0. Comme tous les axes temporels sont lies, cela supprimait le zoom
    % du raster au moindre mouvement du curseur vertical. Memoriser la vue
    % existante avant le redraw et la restaurer sans modifier sa selection.
    preserve_raster_view = false;
    if isappdata(fig,'axRaster') && ...
            isappdata(fig,'raster_display_original_ids')
        axRaster = getappdata(fig,'axRaster');
        raster_ids = getappdata(fig,'raster_display_original_ids');
        if ~isempty(axRaster) && isgraphics(axRaster,'axes') && ...
                ~isempty(raster_ids)
            saved_raster_xlim = xlim(axRaster);
            saved_raster_ylim = ylim(axRaster);
            preserve_raster_view = all(isfinite([saved_raster_xlim saved_raster_ylim])) && ...
                diff(saved_raster_xlim)>0 && diff(saved_raster_ylim)>0;
        end
    end
    auto_detect_and_add(fig);
    if preserve_raster_view && ishghandle(fig) && isgraphics(axRaster,'axes')
        % Restaurer aussi X sur les autres graphes via linkaxes.
        set(axRaster,'XLim',saved_raster_xlim,'YLim',saved_raster_ylim);
    end
    % Synchronisation explicite apres CHAQUE changement de cellule.
    % Ne pas attendre un clic sur le slider raster pour rafraichir son
    % thumb et la fleche noire.
    sync_raster_cell_navigation(fig);
    refresh_full_movie_popup_outlines(fig);
    refresh_tuner_metrics_figure(fig);
    update_psth_current_cell_highlight(fig);
end
function next_cell(fig)
    if ~isappdata(fig,'current_rank')
        idx = 1;
    else
        idx = getappdata(fig,'current_rank');
    end
    if ~isappdata(fig,'order_cells')
        return;
    end
    order_cells = getappdata(fig,'order_cells');
    if isempty(order_cells)
        return;
    end
    idx = min(idx + 1, numel(order_cells));
    update_current_cell(fig, idx);
end
function prev_cell(fig)
    if ~isappdata(fig,'current_rank')
        idx = 1;
    else
        idx = getappdata(fig,'current_rank');
    end
    if ~isappdata(fig,'order_cells')
        return;
    end
    order_cells = getappdata(fig,'order_cells');
    if isempty(order_cells)
        return;
    end
    idx = max(idx - 1, 1);
    update_current_cell(fig, idx);
end
function goto_navigationdex(fig, hEdit)
    if ~isappdata(fig,'order_cells')
        return;
    end
    order_cells = getappdata(fig,'order_cells');
    if isempty(order_cells)
        return;
    end
    if numel(hEdit) > 1
        hEdit = hEdit(1);
    end
    if isempty(hEdit) || ~isgraphics(hEdit)
        return;
    end
    txt = get(hEdit, 'String');
    idx = str2double(txt);
    if ~isfinite(idx)
        idx = 1;
    end
    idx = round(idx);
    idx = max(1, min(numel(order_cells), idx));
    setappdata(fig,'nav_rank', idx);
    viewer_mode = isappdata(fig,'viewer_mode') && getappdata(fig,'viewer_mode');
    locked = isappdata(fig,'cutoff_locked') && getappdata(fig,'cutoff_locked');
    if ~viewer_mode && ~locked
        setappdata(fig,'cutoff_rank', idx);
    end
    set(hEdit, 'String', num2str(idx));
    update_current_cell(fig, idx);
end
%% ===================== CUTOFF =====================
function apply_auto_cutoff(fig)
    if ~ishghandle(fig)
        return;
    end
    if ~isappdata(fig,'n_peaks_all') || ...
            ~isappdata(fig,'opts')
        return;
    end
    n_peaks_all = ...
        getappdata( ...
            fig, ...
            'n_peaks_all');
    opts = ...
        getappdata( ...
            fig, ...
            'opts');
    if isempty(n_peaks_all)
        return;
    end
    nCells = ...
        numel(n_peaks_all);
    % Le cutoff automatique est TOUJOURS calcule sur le referentiel
    % complet du plan. La population actuellement affichee dans le tuner
    % ne sert qu'a la navigation/visualisation et ne doit jamais modifier
    % les statuts sauvegardes.
    all_indices = ...
        (1:nCells).';
    if isempty(all_indices)
        return;
    end
    %==========================================================
    % Peaks
    %==========================================================
    good_by_peaks = ...
        n_peaks_all >= ...
        opts.min_n_peaks_cutoff;
    %==========================================================
    % Mask size
    %==========================================================
    mask_sizes = [];
    if isappdata(fig,'mask_sizes')
        mask_sizes = ...
            getappdata( ...
                fig, ...
                'mask_sizes');
    end
    if ~isempty(mask_sizes) && ...
            numel(mask_sizes) == nCells
        good_by_mask = ...
            mask_sizes >= ...
            opts.min_mask_um2;
    else
        good_by_mask = ...
            true(nCells,1);
    end
    %==========================================================
    % Connectivity
    %==========================================================
    mask_connectivity_ratio = [];
    if isappdata(fig,'mask_connectivity_ratio')
        mask_connectivity_ratio = ...
            getappdata( ...
                fig, ...
                'mask_connectivity_ratio');
    end
    if ~isempty(mask_connectivity_ratio) && ...
            numel(mask_connectivity_ratio) == nCells
        good_by_connectivity = ...
            mask_connectivity_ratio >= ...
            opts.min_mask_connectivity;
    else
        good_by_connectivity = ...
            true(nCells,1);
    end
    cutoff_good = ...
        good_by_peaks & ...
        good_by_mask & ...
        good_by_connectivity;
    %==========================================================
    % cutoff_status GLOBAL
    %
    % Recalculer TOUTES les cellules du plan a chaque validation du
    % cutoff. selected_signal / population affichee n'intervient jamais
    % dans le calcul ni dans la selection sauvegardee.
    %==========================================================
    cutoff_status = ...
        getappdata( ...
            fig, ...
            'cutoff_status');
    if isempty(cutoff_status) || ...
            numel(cutoff_status) ~= nCells
        cutoff_status = ...
            zeros(nCells,1);
    end
    cutoff_status(:) = -1;
    cutoff_status( ...
        all_indices( ...
            cutoff_good(all_indices))) = +1;
    setappdata( ...
        fig, ...
        'cutoff_status', ...
        cutoff_status);
    setappdata( ...
        fig, ...
        'cutoff_validated', ...
        true);
    setappdata( ...
        fig, ...
        'cutoff_locked', ...
        true);
    selected_cells_from_cutoff = ...
        all_indices( ...
            cutoff_status(all_indices) == +1);
    setappdata( ...
        fig, ...
        'selected_cells_from_cutoff', ...
        selected_cells_from_cutoff(:));
    fprintf('\n');
    fprintf('Cutoff applique globalement au plan\n');
    fprintf( ...
        '  Total        : %d\n', ...
        nCells);
    fprintf( ...
        '  Conservees   : %d\n', ...
        sum(cutoff_status == +1));
    fprintf( ...
        '  Exclues      : %d\n', ...
        sum(cutoff_status == -1));
    fprintf( ...
        '  Peaks        : >= %d\n', ...
        opts.min_n_peaks_cutoff);
    fprintf( ...
        '  Mask         : >= %.1f um²\n', ...
        opts.min_mask_um2);
    fprintf( ...
        '  Connectivity : >= %.2f\n', ...
        opts.min_mask_connectivity);
    refresh_selection_order(fig);
end
function validate_selection_filter(fig)
    if ~ishghandle(fig)
        return;
    end
    apply_auto_cutoff(fig);
    % Le tri initial a ete calcule sur les cellules acceptees par cutoff.
    % Si l'utilisateur revalide un cutoff modifie, actualiser son cache.
    % Une suppression ISOLEE ne relance jamais raster_processing : elle
    % disparait simplement de l'ordre memorise. Le tri final, lui, sera
    % systematiquement recalcule au clic sur Confirmer selection.
    if ~getappdata(fig,'viewer_mode')
        DF = getappdata(fig,'DF_sg');
        accepted = find(get_navigation_kept_mask(fig,size(DF,1),false));
        previous = getappdata(fig,'peak_sort_source_ids');
        if isempty(previous)
            previous = zeros(0,1);
        end
        removed = setdiff(previous,accepted);
        added = setdiff(accepted,previous);
        df_changed = isappdata(fig,'peak_sort_df_changed') && ...
            getappdata(fig,'peak_sort_df_changed');
        if ~getappdata(fig,'peak_sort_initialized') || df_changed || ...
                ~isempty(added) || numel(removed)>1
            initialize_peak_raster_sort(fig,accepted,[],[],[],false);
            initialize_motion_energy_sort(fig,accepted,[],false);
        end
    end
    refresh_peak_raster(fig);
    if isappdata(fig,'order_cells')
        order_cells = ...
            getappdata( ...
                fig, ...
                'order_cells');
        fprintf( ...
            'Population affichée après cutoff : %d cellules\n', ...
            numel(order_cells));
    end
end
function kept = get_navigation_kept_mask(fig,nCells,viewer_mode)
    % Referentiel ORIGINAL de F/Combined, jamais les rangs de navigation.
    % Reconstituer le masque depuis la selection SAUVEGARDEE + les seules
    % decisions explicites par ID original. Un changement de population
    % ne peut ainsi jamais exclure en bloc toutes les electroporees.
    if viewer_mode && isappdata(fig,'viewer_initial_kept_mask') && ...
            isappdata(fig,'viewer_cell_decisions')
        initial = getappdata(fig,'viewer_initial_kept_mask');
        decisions = getappdata(fig,'viewer_cell_decisions');
        if numel(initial) == nCells && numel(decisions) == nCells
            kept = logical(initial(:));
            decisions = double(decisions(:));
            changed = isfinite(decisions) & ismember(decisions,[0 1]);
            kept(changed) = logical(decisions(changed));
            return;
        end
    end
    if viewer_mode && isappdata(fig,'viewer_kept_mask')
        % Ancienne interface, pour la compatibilite uniquement.
        saved_mask = getappdata(fig,'viewer_kept_mask');
        if numel(saved_mask) == nCells
            kept = logical(saved_mask(:));
            return;
        end
    end
    if viewer_mode
        kept = false(nCells,1);
        saved = getappdata(fig,'valid_cells_saved');
        if ~isempty(saved)
            saved = round(double(saved(:)));
            saved = saved(isfinite(saved) & saved>=1 & saved<=nCells);
            kept(saved) = true;
        end
        % Ne JAMAIS reutiliser manual_status pour reconstruire le masque
        % Viewer : ses valeurs historiques ne representent pas necessairement
        % la selection reellement enregistree dans valid_cells.
        return;
    else
        % Pendant la detection, le cutoff automatique a deja ete applique.
        effective = get_effective_cell_status(fig);
        kept = false(nCells,1);
        n = min(nCells,numel(effective));
        kept(1:n) = effective(1:n)==1;
    end
    % Les interventions manuelles pilotent le mode normal. Le Viewer
    % moderne retourne plus haut son masque explicite (sans ce bloc).
    manual = getappdata(fig,'manual_status');
    if ~isempty(manual)
        manual = manual(:);
        n = min(nCells,numel(manual));
        kept(1:n) = (kept(1:n) | manual(1:n)==1) & manual(1:n)~=-1;
    end
end
function ids = sort_cell_ids_for_display(fig,ids)
    % Les IDs sont TOUJOURS les indices originaux de F/DF/Raster.
    % Les permutations isort1, au contraire, indexent les lignes du DF
    % selectionne. Ne jamais les appliquer directement au raster complet.
    ids = ids(:);
    if isempty(ids)
        return;
    end
    mode = getappdata(fig,'navigation_sort_mode');
    switch mode
        case 'quality'
            quality = getappdata(fig,'score_quality');
            scores = -inf(numel(ids),1);
            valid = ids>=1 & ids<=numel(quality);
            scores(valid) = double(quality(ids(valid)));
            scores(~isfinite(scores)) = -inf;
            % Qualite affichee de la PIRE vers la MEILLEURE.
            [~,permutation] = sortrows([scores double(ids)],[1 2]);
            ids = ids(permutation);
        case 'motion'
            % Corrélation Pearson signée, décroissante : les cellules les
            % plus positivement couplées à la motion energy sont en premier.
            ids = sorted_original_motion_ids(fig,ids);
        otherwise
            % Viewer : isort1 sauvegarde. Detection : isort1 du cutoff.
            % Les cellules recemment rejetees sont filtrees sans nouveau tri.
            ids = sorted_original_peak_ids(fig,ids);
    end
end
function refresh_selection_order(fig)
    if ~isappdata(fig,'DF_sg') || isempty(getappdata(fig,'DF_sg'))
        update_empty_navigation(fig);
        return;
    end
    nCells = size(getappdata(fig,'DF_sg'),1);
    %==========================================================
    % Mode viewer
    %==========================================================
    viewer_mode = ...
        isappdata(fig,'viewer_mode') && ...
        getappdata(fig,'viewer_mode');
    %==========================================================
    % Population active
    %==========================================================
    active_indices = ...
        get_active_population_indices( ...
            fig, ...
            nCells);
    kept = get_navigation_kept_mask(fig,nCells,viewer_mode);
    if strcmp(getappdata(fig,'navigation_sort_mode'),'quality')
        % Inclure egalement les rejetees dans le classement par qualite :
        % cocher Show rejected cells ne change donc pas les rangs relatifs.
        order_cells_all = sort_cell_ids_for_display(fig,active_indices);
    else
        % isort1 ne porte que sur les cellules acceptees : conserver son
        % ordre, puis placer les rejetees en fin de navigation optionnelle.
        accepted_ids = active_indices(kept(active_indices));
        rejected_ids = active_indices(~kept(active_indices));
        order_cells_all = [ ...
            sort_cell_ids_for_display(fig,accepted_ids); ...
            sort_cell_ids_for_display(fig,rejected_ids)];
    end
    % Conserver le pool COMPLET de la population (y compris 0 pic).
    % Le bouton a etat change uniquement la liste de navigation.
    setappdata(fig,'order_cells_all',order_cells_all);
    show_rejected = ...
        isappdata(fig,'show_rejected_cells') && ...
        getappdata(fig,'show_rejected_cells');
    if show_rejected
        order_cells = order_cells_all;
    else
        order_cells = order_cells_all(kept(order_cells_all));
    end
    setappdata( ...
        fig, ...
        'order_cells', ...
        order_cells);
    if isempty(order_cells)
        update_empty_navigation(fig);
        return;
    end
    %==========================================================
    % Conserver cellule courante si possible
    %==========================================================
    old_cid = [];
    if isappdata(fig,'cell_id')
        old_cid = ...
            getappdata( ...
                fig, ...
                'cell_id');
    end
    idx = 1;
    if ~isempty(old_cid)
        k = ...
            find( ...
                order_cells == old_cid, ...
                1);
        if ~isempty(k)
            idx = k;
        elseif isappdata(fig,'current_rank') && ...
                ~isempty(getappdata(fig,'current_rank'))
            % La cellule exclue a quitte la liste : rester au meme rang
            % (cellule suivante), pas revenir brutalement au debut.
            idx = min(numel(order_cells),getappdata(fig,'current_rank'));
        end
    end
    idx = ...
        max( ...
            1, ...
            min( ...
                numel(order_cells), ...
                idx));
    setappdata( ...
        fig, ...
        'current_rank', ...
        idx);
    setappdata( ...
        fig, ...
        'nav_rank', ...
        idx);
    if ~isempty(old_cid) && ~isequal(old_cid,order_cells(idx))
        pause_behavior_movie(fig);
        reset_roi_movie_display(fig);
    end
    setappdata( ...
        fig, ...
        'cell_id', ...
        order_cells(idx));
    %==========================================================
    % Slider
    %==========================================================
    sldr = ...
        findobj( ...
            fig, ...
            'Tag', ...
            'sldr_nav_cell');
    if ~isempty(sldr) && ...
            isgraphics(sldr)
        n = ...
            numel(order_cells);
        step = ...
            1 / ...
            max(1,n-1);
        set( ...
            sldr, ...
            'Min',1, ...
            'Max',max(1,n), ...
            'Value',idx, ...
            'SliderStep', ...
            [step min(1,10*step)], ...
            'Enable','on');
    end
    % Reactiver les decisions manuelles apres un pool provisoirement vide.
    set(findobj(fig,'Style','pushbutton','String','Garder cellule'),'Enable','on');
    set(findobj(fig,'Style','pushbutton','String','Exclure cellule'),'Enable','on');
    %==========================================================
    % Label navigation
    %==========================================================
    lbl = ...
        findobj( ...
            fig, ...
            'Tag', ...
            'lbl_nav_cell');
    if ~isempty(lbl)
        lbl.String = ...
            sprintf( ...
                'Navigation cellule\n(%d / %d)', ...
                idx, ...
                numel(order_cells));
    end
    update_navigation_identification(fig);
    %==========================================================
    % Affichage cellule
    %==========================================================
    auto_detect_and_add(fig);
    sync_raster_cell_navigation(fig);
    update_psth_current_cell_highlight(fig);
end
function update_empty_navigation(fig)
    setappdata(fig,'order_cells',[]);
    setappdata(fig,'cell_id',[]);
    setappdata(fig,'current_rank',[]);
    setappdata(fig,'nav_rank',[]);
    update_psth_current_cell_highlight(fig);
    % Pas de cellule courante : retirer le marqueur a droite du raster.
    update_current_cell_raster_arrow(fig);
    pause_behavior_movie(fig);
    reset_roi_movie_display(fig);
    sldr = ...
        findobj( ...
            fig, ...
            'Tag', ...
            'sldr_nav_cell');
    if ~isempty(sldr) && ...
            isgraphics(sldr)
        set( ...
            sldr, ...
            'Min',1, ...
            'Max',1, ...
            'Value',1, ...
            'SliderStep',[1 1], ...
            'Enable','off');
    end
    set(findobj(fig,'Style','pushbutton','String','Garder cellule'),'Enable','off');
    set(findobj(fig,'Style','pushbutton','String','Exclure cellule'),'Enable','off');
    lbl = ...
        findobj( ...
            fig, ...
            'Tag', ...
            'lbl_nav_cell');
    if ~isempty(lbl)
        lbl.String = ...
            sprintf('Navigation cellule\n(0 / 0)');
    end
    hIdentity = findobj(fig,'Tag','lbl_nav_identification');
    if ~isempty(hIdentity) && isgraphics(hIdentity)
        set(hIdentity,'String','');
    end
    % Ne pas laisser la trace d'une cellule rejetee dans une navigation
    % devenue vide. Les badframes et le marqueur temporel sont conserves.
    if isappdata(fig,'ax1')
        ax = getappdata(fig,'ax1');
        if ~isempty(ax) && isgraphics(ax,'axes')
            kids = allchild(ax);
            keep_kids = false(size(kids));
            hBad = getappdata(fig,'hBadPatch_ax1');
            hStim = getappdata(fig,'hStimPatch_ax1');
            hCursor = getappdata(fig,'shared_movie_cursor');
            if ~isempty(hBad) && isgraphics(hBad)
                keep_kids = keep_kids | kids == hBad;
            end
            if ~isempty(hStim) && isgraphics(hStim)
                keep_kids = keep_kids | kids == hStim;
            end
            if ~isempty(hCursor) && isgraphics(hCursor)
                keep_kids = keep_kids | kids == hCursor;
            end
            delete(kids(~keep_kids));
            text(ax,0.5,0.5,'Aucune cellule acceptee', ...
                'Units','normalized','HorizontalAlignment','center', ...
                'HitTest','off');
        end
    end
    if isappdata(fig,'axF0')
        ax = getappdata(fig,'axF0');
        if ~isempty(ax) && isgraphics(ax,'axes')
            kids = allchild(ax);
            keep_kids = false(size(kids));
            hBad = getappdata(fig,'hBadPatch_axF0');
            hStim = getappdata(fig,'hStimPatch_axF0');
            hCursor = getappdata(fig,'shared_movie_cursor_f0');
            if ~isempty(hBad) && isgraphics(hBad)
                keep_kids = keep_kids | kids == hBad;
            end
            if ~isempty(hStim) && isgraphics(hStim)
                keep_kids = keep_kids | kids == hStim;
            end
            if ~isempty(hCursor) && isgraphics(hCursor)
                keep_kids = keep_kids | kids == hCursor;
            end
            delete(kids(~keep_kids));
        end
    end
    if isappdata(fig,'axROI')
        ax = getappdata(fig,'axROI');
        if ~isempty(ax) && isgraphics(ax,'axes')
            % Quand aucune cellule ne peut etre affichee, ne pas montrer
            % son ancien masque ni son ancien film ROI.
            reset_roi_movie_display(fig);
            cla(ax);
            text(ax,0.5,0.5,'Aucune cellule', ...
                'Units','normalized','HorizontalAlignment','center');
            axis(ax,'off');
        end
    end
end
function update_navigation_identification(fig)
    % Les identifiants affichés ici sont indépendants de la population
    % actuellement utilisée comme filtre de navigation :
    %   - Combined = ID original dans le référentiel complet (1-based) ;
    %   - iscell   = indice Suite2p affiché dans le tuner (0-based).
    hIdentity = findobj(fig,'Tag','lbl_nav_identification');
    if isempty(hIdentity) || ~isgraphics(hIdentity) || ...
            ~isappdata(fig,'cell_id') || ~isappdata(fig,'DF_sg')
        return;
    end
    cell_id = getappdata(fig,'cell_id');
    DF = getappdata(fig,'DF_sg');
    if isempty(cell_id) || ~isscalar(cell_id) || ...
            ~isfinite(cell_id) || isempty(DF)
        set(hIdentity,'String','');
        return;
    end
    nCells = size(DF,1);
    cell_id = round(double(cell_id));
    iscell_value = NaN;
    if isappdata(fig,'iscell_idx_display')
        iscell_indices = getappdata(fig,'iscell_idx_display');
        if cell_id >= 1 && cell_id <= numel(iscell_indices) && ...
                isfinite(iscell_indices(cell_id))
            iscell_value = round(double(iscell_indices(cell_id))) - 1;
        end
    end
    if isfinite(iscell_value)
        index_label = sprintf('Combined : %d/%d\niscell : %d', ...
            cell_id,nCells,iscell_value);
    else
        index_label = sprintf('Combined : %d/%d\niscell : -', ...
            cell_id,nCells);
    end
    set(hIdentity,'String',index_label);
    % Les champs editables d'acces direct sont volontairement independants
    % de la navigation courante. Seul l'utilisateur modifie leur contenu.
end
function goto_identifier_keyrelease(fig,hEdit,evnt,kind)
    % Valider uniquement avec Entrée. Utiliser KeyReleaseFcn pour que MATLAB
    % ait déjà validé la nouvelle String du champ avant de la lire.
    % Le KeyPressFcn global de la figure utilise aussi Entrée pour
    % "Garder cellule" ; navigate_cells() ignore donc explicitement Entrée
    % lorsque l'un de ces champs a le focus.
    if isempty(evnt)
        return;
    end
    try
        key = lower(char(string(evnt.Key)));
    catch
        return;
    end
    if ~ismember(key,{'return','enter'})
        return;
    end
    goto_cell_by_identifier(fig,hEdit,kind);
end
function goto_cell_by_identifier(fig,hEdit,kind)
    if isempty(fig) || ~ishghandle(fig) || ...
            isempty(hEdit) || ~isgraphics(hEdit) || ...
            ~isappdata(fig,'DF_sg')
        return;
    end
    DF = getappdata(fig,'DF_sg');
    nCells = size(DF,1);
    if nCells < 1
        return;
    end
    requested = str2double(get(hEdit,'String'));
    if ~isfinite(requested) || requested ~= round(requested)
        warning('peak_detection_tuner:InvalidGotoIndex', ...
            'Indice invalide : entrer un entier.');
        update_navigation_identification(fig);
        return;
    end
    requested = round(double(requested));
    switch lower(char(string(kind)))
        case 'combined'
            cid = requested;
            if cid < 1 || cid > nCells
                warning('peak_detection_tuner:CombinedIndexOutOfRange', ...
                    'Indice Combined %d hors limites [1, %d].',cid,nCells);
                update_navigation_identification(fig);
                return;
            end
        case 'iscell'
            if ~isappdata(fig,'iscell_idx_display')
                warning('peak_detection_tuner:MissingIscellIndex', ...
                    'Aucun indice iscell disponible pour ce plan.');
                update_navigation_identification(fig);
                return;
            end
            iscell_indices = getappdata(fig,'iscell_idx_display');
            displayed_indices = round(double(iscell_indices(:))) - 1;
            cid = find(isfinite(displayed_indices) & ...
                displayed_indices == requested,1,'first');
            if isempty(cid)
                warning('peak_detection_tuner:IscellIndexNotFound', ...
                    'Indice iscell %d introuvable dans ce plan.',requested);
                update_navigation_identification(fig);
                return;
            end
        otherwise
            return;
    end
    select_combined_cell_in_tuner(fig,cid);
end

function select_combined_cell_in_tuner(fig,cid)
    % Navigation commune pour la saisie d'un ID et le clic sur le film.
    % Toujours utiliser les IDs originaux Combined. Les cellules exclues
    % restent accessibles sans changer leur statut de selection.
    if isempty(fig) || ~ishghandle(fig) || ...
            ~isappdata(fig,'DF_sg') || ~isscalar(cid) || ...
            ~isnumeric(cid) || ~isfinite(cid)
        return;
    end
    nCells = size(getappdata(fig,'DF_sg'),1);
    cid = round(double(cid));
    if cid<1 || cid>nCells
        return;
    end
    % Si la cible n'appartient pas au filtre de population courant,
    % basculer automatiquement en Combined. Cela ne modifie aucune
    % sélection : selected_signal est uniquement un filtre d'affichage.
    active_ids = get_active_population_indices(fig,nCells);
    if ~ismember(cid,active_ids)
        setappdata(fig,'selected_signal','combined');
        tags = {'cb_population_gcamp', ...
            'cb_population_electroporated','cb_population_combined'};
        for kk = 1:numel(tags)
            h = findobj(fig,'Tag',tags{kk});
            if ~isempty(h) && isgraphics(h)
                set(h,'Value',strcmp(tags{kk},'cb_population_combined'));
            end
        end
        update_population_action_buttons(fig);
        update_population_window_title(fig);
        refresh_selection_order(fig);
        refresh_peak_raster(fig);
    end
    % Une cellule rejetée peut être absente de la navigation lorsque
    % "Show rejected cells" est décoché. La rendre visible afin que la
    % commande d'accès direct mène toujours à l'ID demandé.
    order_cells = [];
    if isappdata(fig,'order_cells')
        order_cells = getappdata(fig,'order_cells');
    end
    if ~ismember(cid,order_cells)
        order_all = [];
        if isappdata(fig,'order_cells_all')
            order_all = getappdata(fig,'order_cells_all');
        end
        if ismember(cid,order_all)
            setappdata(fig,'show_rejected_cells',true);
            hShow = findobj(fig,'Tag','cb_show_rejected_cells');
            if ~isempty(hShow) && isgraphics(hShow)
                set(hShow,'Value',1);
            end
            refresh_selection_order(fig);
            refresh_peak_raster(fig);
        end
    end
    order_cells = getappdata(fig,'order_cells');
    idx = find(order_cells == cid,1,'first');
    if isempty(idx)
        warning('peak_detection_tuner:GotoCellUnavailable', ...
            'Cellule Combined %d indisponible dans la navigation.',cid);
        update_navigation_identification(fig);
        return;
    end
    update_current_cell(fig,idx);
end
function navigate_cells(fig, evnt)
    % Entrée dans les champs d'accès direct sert uniquement à naviguer.
    % Ne jamais laisser ce même appui déclencher le raccourci global
    % "Garder cellule".
    hFocus = get(fig,'CurrentObject');
    if ~isempty(hFocus) && isgraphics(hFocus)
        focusTag = get(hFocus,'Tag');
        if any(strcmp(focusTag,{'edit_goto_combined','edit_goto_iscell'}))
            return;
        end
    end
    switch evnt.Key
        case 'rightarrow'
            next_cell(fig);
        case 'leftarrow'
            prev_cell(fig);
        case {'delete','backspace'}
            exclude_cell(fig);
        case {'return','space'}
            keep_cell(fig);
    end
end
%% ===================== MANUAL SELECTION =====================
function keep_cell(fig)
    change_single_cell_selection(fig,+1);
end
function exclude_cell(fig)
    change_single_cell_selection(fig,-1);
end
function change_single_cell_selection(fig,decision)
    % Un clic = une seule modification, reperee par l'ID original de F.
    % Les callbacks peuvent etre reentres pendant les redraws MATLAB :
    % empecher qu'un meme clic traite successivement plusieurs cellules.
    if isempty(fig) || ~ishghandle(fig) || ...
            ~isappdata(fig,'cell_id') || ...
            ~isappdata(fig,'manual_status')
        return;
    end
    if isappdata(fig,'manual_selection_busy') && ...
            getappdata(fig,'manual_selection_busy')
        return;
    end
    setappdata(fig,'manual_selection_busy',true);
    cleanup = onCleanup(@() setappdata_if_valid( ...
        fig,'manual_selection_busy',false)); %#ok<NASGU>
    cid = getappdata(fig,'cell_id');
    manual_status = getappdata(fig,'manual_status');
    if isempty(cid) || ~isscalar(cid) || ~isnumeric(cid) || ...
            ~isfinite(cid) || cid~=round(cid) || ...
            cid<1 || cid>numel(manual_status)
        return;
    end
    cid = double(cid);
    manual_status = manual_status(:);
    viewer_mode = isappdata(fig,'viewer_mode') && ...
        getappdata(fig,'viewer_mode');
    nCells = numel(manual_status);
    % Toujours manipuler l'ID ORIGINAL, meme en mode Process. Le rang dans
    % la sous-population electroporee n'est jamais un ID de cellule.
    active_ids = get_active_population_indices(fig,nCells);
    if ~ismember(cid,active_ids)
        warning('peak_detection_tuner:invalidCellPopulation', ...
            'La cellule %d ne fait pas partie de la population active.',cid);
        return;
    end
    kept_before = get_navigation_kept_mask(fig,nCells,viewer_mode);
    desired = decision==+1;
    % Memoriser la vue AVANT que l'exclusion/reintegration change les rangs.
    % Le raster peut etre entierement reconstruit, mais le zoom et la
    % position relative de la cellule courante doivent etre preserves.
    raster_view_before = [];
    if isappdata(fig,'axRaster') && ...
            isappdata(fig,'raster_display_original_ids')
        axRaster = getappdata(fig,'axRaster');
        ids_before = getappdata(fig,'raster_display_original_ids');
        if ~isempty(axRaster) && isgraphics(axRaster,'axes') && ...
                ~isempty(ids_before)
            raster_view_before = struct( ...
                'xlim',xlim(axRaster), ...
                'ylim',ylim(axRaster), ...
                'ids',ids_before(:), ...
                'selected_id',cid);
        end
    end
    if viewer_mode
        if kept_before(cid)==desired
            update_population_action_buttons(fig);
            return;
        end
        initial_kept = getappdata(fig,'viewer_initial_kept_mask');
        decisions = getappdata(fig,'viewer_cell_decisions');
        initial_manual = getappdata(fig,'viewer_initial_manual_status');
        if numel(initial_kept)~=nCells || numel(decisions)~=nCells
            error('peak_detection_tuner:invalidViewerSelection', ...
                'Masque Viewer incoherent : exclusion annulee, rien a sauvegarder.');
        end
        decisions = double(decisions(:));
        initial_kept = logical(initial_kept(:));
        if desired==initial_kept(cid)
            decisions(cid) = NaN; % action annulee
        else
            decisions(cid) = double(desired);
        end
        kept_after = initial_kept;
        modified_ids = isfinite(decisions) & ismember(decisions,[0 1]);
        kept_after(modified_ids) = logical(decisions(modified_ids));
        % Garde atomique : pour CET clic, une seule cellule peut changer.
        if ~isequal(find(kept_before~=kept_after),cid)
            error('peak_detection_tuner:bulkExclusionPrevented', ...
                'Exclusion multiple evitee : aucun changement applique.');
        end
        setappdata(fig,'viewer_cell_decisions',decisions);
        setappdata(fig,'viewer_kept_mask',kept_after);
        if numel(initial_manual)==nCells && desired==initial_kept(cid)
            manual_status(cid) = initial_manual(cid);
        else
            manual_status(cid) = decision;
        end
    else
        % En mode Process, la decision doit affecter exactement UN bit du
        % masque d'acceptation. Conserver le statut precedent pour pouvoir
        % annuler proprement une eventuelle anomalie de sous-population.
        manual_status_before = manual_status;
        manual_status(cid) = decision;
    end
    setappdata(fig,'manual_status',manual_status);
    if ~viewer_mode
        expected_kept = kept_before;
        expected_kept(cid) = desired;
        kept_after = get_navigation_kept_mask(fig,nCells,false);
        if ~isequal(kept_after,expected_kept)
            setappdata(fig,'manual_status',manual_status_before);
            warning('peak_detection_tuner:bulkExclusionPrevented', ...
                ['Selection incoherente en mode Process : ' ...
                 'aucun changement applique.']);
            return;
        end
    end
    update_population_action_buttons(fig);
    refresh_selection_order(fig);
    refresh_peak_raster(fig,raster_view_before);
    % Verifier APRES le redraw : l'affichage ne doit jamais entrainer de
    % nouvelles exclusions. La meme garde vaut en Viewer et en Process.
    kept_check = get_navigation_kept_mask(fig,nCells,viewer_mode);
    if ~isequal(kept_check,kept_after)
        if ~viewer_mode
            setappdata(fig,'manual_status',manual_status_before);
            refresh_selection_order(fig);
            refresh_peak_raster(fig);
        end
        error('peak_detection_tuner:selectionChangedDuringRefresh', ...
            'Selection modifiee pendant le rafraichissement : operation annulee.');
    end
    % Une suppression/reintegration doit rafraichir le pouce ET la fleche
    % avant de rendre la main, sans attendre un autre mouvement de souris.
    % Ne pas utiliser "limitrate" ici : MATLAB peut ignorer ce dernier
    % repaint lorsqu'un rafraichissement vient juste de se produire.
    sync_raster_cell_navigation(fig);
    try
        drawnow nocallbacks;
    catch
        drawnow;
    end
end
function modified = viewer_has_pending_changes(fig)
    % Source de verite pour Confirmer selection en mode Viewer.
    % Une action annulee (cellule restauree, parametre remis a sa valeur
    % initiale, statut du plan retabli) ne doit pas rester marquee modifiee.
    modified = false;
    if ~ishghandle(fig) || ~getappdata(fig,'viewer_mode')
        return;
    end
    initial_kept = getappdata(fig,'viewer_initial_kept_mask');
    selection_changed = false;
    if ~isempty(initial_kept)
        current_kept = get_navigation_kept_mask( ...
            fig,numel(initial_kept),true);
        selection_changed = ~isequal( ...
            logical(current_kept(:)),logical(initial_kept(:)));
    end
    setappdata(fig,'selection_modified',selection_changed);
    opts_initial = getappdata(fig,'opts_initial');
    opts_current = getappdata(fig,'opts');
    changed_fields = {};
    initial_fields = fieldnames(opts_initial);
    for k = 1:numel(initial_fields)
        field = initial_fields{k};
        if ~isfield(opts_current,field) || ...
                ~isequaln(opts_current.(field),opts_initial.(field))
            changed_fields{end+1} = field; %#ok<AGROW>
        end
    end
    setappdata(fig,'viewer_changed_param_fields',changed_fields);
    params_changed = ~isempty(changed_fields);
    setappdata(fig,'detection_params_modified',params_changed);
    setappdata(fig,'peak_sort_df_changed', ...
        any(ismember(changed_fields,{'detection_mode','window_size_s','savgol_win_ms','savgol_poly'})));
    recording_changed = ~isequal( ...
        normalize_recording_keep(getappdata(fig,'recording_keep')), ...
        normalize_recording_keep(getappdata(fig,'recording_keep_initial')));
    setappdata(fig,'recording_keep_modified',recording_changed);
    % Commentaire, cellule courante, ordre de navigation et population
    % affichee ne changent pas les resultats de detection.
    modified = selection_changed || params_changed || recording_changed;
end
function update_population_action_buttons(fig)
    if ~ishghandle(fig)
        return;
    end
    viewer_mode = ...
        isappdata(fig,'viewer_mode') && ...
        getappdata(fig,'viewer_mode');
    btn_confirm = ...
        findobj( ...
            fig, ...
            'Tag', ...
            'btn_confirm_selection');
    %==========================================================
    % VIEWER
    %
    % Confirmation depuis n'importe quelle population,
    % mais uniquement s'il existe une modification.
    %==========================================================
    if viewer_mode
        modified = viewer_has_pending_changes(fig);
        if ~isempty(btn_confirm)
            set( ...
                btn_confirm, ...
                'Enable', ...
                on_off(modified));
        end
        return;
    end
    %==========================================================
    % MODE NORMAL
    %
    % Confirmation depuis n'importe quelle population.
    %==========================================================
    if ~isempty(btn_confirm)
        set( ...
            btn_confirm, ...
            'Enable', ...
            'on');
    end
end
function value = normalize_recording_keep(value)
    if ~(isnumeric(value) || islogical(value)) || ...
            ~isscalar(value) || ~isreal(value) || ...
            ~isfinite(double(value)) || ~ismember(double(value),[0 1])
        value = [];
    else
        value = double(value);
    end
end
function refresh_recording_keep_indicator(fig)
    if ~ishghandle(fig), return; end
    value = normalize_recording_keep(getappdata(fig,'recording_keep'));
    led = findobj(fig,'Tag','lbl_recording_led');
    keep = findobj(fig,'Tag','btn_keep_recording');
    reject = findobj(fig,'Tag','btn_reject_recording');
    if isempty(value)
        c = [.50 .50 .50];
    elseif value == 1
        c = [.06 .65 .12];
    else
        c = [.87 .12 .12];
    end
    if ~isempty(led), set(led,'ForegroundColor',c); end
    if ~isempty(keep)
        set(keep,'BackgroundColor',[.94 .94 .94],'FontWeight','normal');
        if isequal(value,1)
            set(keep,'BackgroundColor',[.28 .77 .34],'FontWeight','bold');
        end
    end
    if ~isempty(reject)
        set(reject,'BackgroundColor',[.94 .94 .94],'FontWeight','normal');
        if isequal(value,0)
            set(reject,'BackgroundColor',[.94 .39 .39],'FontWeight','bold');
        end
    end
end
function set_recording_keep(fig,value)
    if ~ishghandle(fig), return; end
    value = normalize_recording_keep(value);
    if isempty(value), return; end
    setappdata(fig,'recording_keep',value);
    original = getappdata(fig,'recording_keep_initial');
    setappdata(fig,'recording_keep_modified',~isequal(original,value));
    refresh_recording_keep_indicator(fig);
    update_population_action_buttons(fig);
end
function answered = ask_recording_keep(fig,action)
    % Cette question n'est affichee qu'au moment d'une confirmation.
    % Fermer le Viewer ne demande jamais de statut. Cancel conserve [] et
    % autorise la confirmation des autres modifications.
    answered = false;
    if ~ishghandle(fig), return; end
    if nargin < 2, action = 'confirm'; end %#ok<NASGU>
    consequence = ...
        'Cancel : confirmer la selection sans renseigner le statut.';
    current_plane = getappdata(fig,'plane') - 1;
    response = questdlg( ...
        sprintf(['Souhaites-tu conserver le plan %d de cet enregistrement ' ...
                 'pour les analyses ulterieures ?\n\n%s'], ...
                 current_plane,consequence), ...
        sprintf('Decision pour le plan %d',current_plane), ...
        'Keep recording','Rejected recording','Cancel','Cancel');
    switch response
        case 'Keep recording'
            set_recording_keep(fig,1);
            answered = true;
        case 'Rejected recording'
            set_recording_keep(fig,0);
            answered = true;
        otherwise
            % Keep recording_keep = [] and continue the caller's action.
    end
end
function confirm_selection_and_close(fig,synchronous_frames)
    if isempty(fig) || ~ishghandle(fig), return; end
    % Garde supplementaire : interdire aussi l'appel direct du callback
    % lorsque le bouton est desactive (pas de changement effectif).
    if getappdata(fig,'viewer_mode') && ~viewer_has_pending_changes(fig)
        update_population_action_buttons(fig);
        return;
    end
    % Si aucun statut recording n'a encore ete choisi, proposer le choix
    % une seule fois au moment de la confirmation. Cancel laisse le statut
    % vacant mais n'empeche pas de confirmer les autres modifications.
    if isempty(normalize_recording_keep(getappdata(fig,'recording_keep')))
        ask_recording_keep(fig,'confirm');
    end
    % Confirmation DIRECTE : aucune etape intermediaire.
    setappdata(fig,'selection_confirmed',true);
    finalize_and_close(fig,synchronous_frames);
end
function [ ...
        invalid_cells, ...
        valid_cells, ...
        DF_sg, ...
        DF_raw, ...
        F0, ...
        noise_est, ...
        Raster, ...
        Acttmp2, ...
        MAct, ...
        thresholds, ...
        summary ...
    ] = ...
    save_viewer_selection( ...
        fig, ...
        synchronous_frames)
    %==============================================================
    % PARAMETRES MODIFIES DANS LE VIEWER
    %
    % Pendant le déplacement des sliders, seule la cellule courante
    % est recalculée pour garder une interface fluide.
    % Au moment de Confirmer :
    %   - preprocessing modifie -> recalcul complet depuis F brut ;
    %   - autres paramètres -> recalcul des pics depuis le DF courant,
    %     sans repasser par F_processing.
    %==============================================================
    params_modified = ...
        isappdata(fig,'detection_params_modified') && ...
        getappdata(fig,'detection_params_modified');
    changed_fields = {};
    if isappdata(fig,'viewer_changed_param_fields')
        changed_fields = ...
            getappdata(fig,'viewer_changed_param_fields');
    end
    preprocessing_changed = ...
        any( ...
            ismember( ...
                changed_fields, ...
                {'window_size_s','savgol_win_ms','savgol_poly'}));
    if params_modified
        % IMPORTANT :
        % - preprocessing modifie -> repartir du F brut complet ;
        % - autre parametre -> conserver DF/F0 sauvegardes et recalculer
        %   qualite/pics directement a partir du DF courant.
        recompute_viewer_detection_all( ...
            fig, ...
            preprocessing_changed);
    end
    %==============================================================
    % Données complètes reconstruites par le Viewer
    %==============================================================
    DF_sg_all = ...
        getappdata(fig,'DF_sg');
    DF_raw_all = ...
        getappdata(fig,'DF_raw');
    F0_all = ...
        getappdata(fig,'F0');
    noise_est_all = ...
        getappdata(fig,'noise_est');
    Raster_all = ...
        getappdata(fig,'Raster_saved');
    Acttmp2_all = ...
        getappdata(fig,'Acttmp2_saved');
    thresholds_all = ...
        getappdata(fig,'thresholds_saved');
    nCells = ...
        size(DF_sg_all,1);
    Nz = ...
        size(DF_sg_all,2);
    %==============================================================
    % Source unique de selection en Viewer : masque par ID original.
    % L'exclusion ou la reintegration d'une cellule ne doit jamais
    % reappliquer un ancien vecteur de statuts a tout le plan.
    %==============================================================
    keep_mask = get_navigation_kept_mask(fig,nCells,true);
    % Conserver les statuts manuels pour le recapitulatif, sans les
    % utiliser une deuxieme fois pour reconstituer la selection.
    manual_status = getappdata(fig,'manual_status');
    if isempty(manual_status) || numel(manual_status)~=nCells
        manual_status = zeros(nCells,1);
    else
        manual_status = manual_status(:);
    end
    %==============================================================
    % Résultat final
    %==============================================================
    valid_cells = ...
        find(keep_mask);
    valid_cells = ...
        valid_cells(:);
    invalid_cells = ...
        ~keep_mask;
    %==============================================================
    % Sorties complètes pour results_*.mat
    %
    % Les statuts et valid_cells décrivent la sélection. Les traces de
    % toutes les cellules restent disponibles dans le fichier résultat.
    %==============================================================
    DF_sg = ...
        DF_sg_all;
    DF_raw = ...
        DF_raw_all;
    F0 = ...
        F0_all;
    noise_est = ...
        noise_est_all;
    Raster = ...
        Raster_all;
    Acttmp2 = ...
        Acttmp2_all;
    thresholds = ...
        thresholds_all;
    Raster_kept = ...
        Raster_all(valid_cells,:);
    %==============================================================
    % MAct doit refléter uniquement la population retenue
    %==============================================================
    if Nz > synchronous_frames
        MAct = ...
            zeros( ...
                1, ...
                Nz - synchronous_frames);
        for i = 1:(Nz - synchronous_frames)
            MAct(i) = ...
                sum( ...
                    max( ...
                        Raster_kept(:,i:i+synchronous_frames), ...
                        [], ...
                        2));
        end
    else
        MAct = ...
            zeros(1,0);
    end
    %==============================================================
    % SELECTION SUMMARY MINIMAL
    %==============================================================
    cutoff_status = [];
    if isappdata(fig,'cutoff_status')
        cutoff_status = getappdata(fig,'cutoff_status');
    end
    if isempty(cutoff_status) || numel(cutoff_status) ~= nCells
        cutoff_status = zeros(nCells,1);
    else
        cutoff_status = cutoff_status(:);
    end
    effective_status = -ones(nCells,1);
    effective_status(keep_mask) = +1;
    summary = struct();
    summary.manual_status = manual_status(:);
    summary.cutoff_status = cutoff_status(:);
    summary.effective_status = effective_status(:);
    if isappdata(fig,'comment')
        summary.comment = getappdata(fig,'comment');
    else
        summary.comment = '';
    end
end
function finalize_and_close( ...
        fig, ...
        synchronous_frames)
    confirmed = isappdata(fig,'selection_confirmed') && ...
        getappdata(fig,'selection_confirmed');
    viewer_mode = isappdata(fig,'viewer_mode') && ...
        getappdata(fig,'viewer_mode');
    original = getappdata(fig,'recording_keep_initial');
    % A recording-only decision must not recompute detection or sort.
    if viewer_mode && confirmed && ...
            ~getappdata(fig,'selection_modified') && ...
            ~getappdata(fig,'detection_params_modified')
        setappdata(fig,'selection_confirmed',false);
        confirmed = false;
        if ~isequal(original,getappdata(fig,'recording_keep'))
            setappdata(fig,'recording_keep_metadata_commit',true);
        end
    end
    % Une fermeture par la croix ne demande jamais le statut du plan et
    % ne valide pas une modification Keep/Reject non confirmee. Le statut
    % n'est engage que par le bouton "Confirmer selection".
    %==============================================================
    % STOP ROI MOVIE / TIMER
    %==============================================================
    % Fermer le debounce et les deux timers ainsi que le lecteur TIFF.
    % La fermeture sans confirmation ne sauvegarde aucune detection.
    stop_cell_navigation_timer(fig);
    reset_roi_movie_display(fig);
    reset_behavior_movie_display(fig,true);
    %==============================================================
    % CONFIRMATION OBLIGATOIRE
    %
    % Fermer avec la croix ne doit JAMAIS produire de nouvelles
    % sorties, en Viewer comme en mode normal.
    %
    % Seul "Confirmer sélection" autorise la sauvegarde.
    %==============================================================
    confirmed = ...
        isappdata(fig,'selection_confirmed') && ...
        getappdata(fig,'selection_confirmed');
    if ~confirmed
        if ishghandle(fig)
            uiresume(fig);
        end
        return;
    end
    %==============================================================
    % MODE
    %==============================================================
    viewer_mode = ...
        isappdata(fig,'viewer_mode') && ...
        getappdata(fig,'viewer_mode');
    %==============================================================
    % VIEWER
    %==============================================================
    if viewer_mode
    [ ...
        invalid_cells, ...
        valid_cells, ...
        DF_sg_selected, ...
        DF_raw_selected, ...
        F0_selected, ...
        noise_est_selected, ...
        Raster_selected, ...
        Acttmp2_selected, ...
        MAct_selected, ...
        thresholds_selected, ...
        summary ...
    ] = ...
        save_viewer_selection( ...
            fig, ...
            synchronous_frames);
    % Confirmer : retrier le DF final, sans retri pendant les exclusions.
    [isort1_selected,isort2_selected,Sm_selected] = ...
        get_confirmed_peak_sort(fig,valid_cells,DF_sg_selected(valid_cells,:));
    isort_motion_selected = ...
        get_confirmed_motion_sort( ...
            fig,valid_cells,DF_sg_selected(valid_cells,:));
    %==========================================================
    % Mise à jour du tableau Excel en mode Viewer
    %==========================================================
    try
        update_cell_selection_summary( ...
            fig, ...
            valid_cells);
    catch ME
        warning( ...
            ['Impossible de mettre à jour le tableau ' ...
             'de sélection en mode Viewer : %s'], ...
            ME.message);
    end
    %==========================================================
    % Orig -> new
    %==========================================================
    orig2new = ...
        nan( ...
            max( ...
                [valid_cells(:); 1]), ...
            1);
        %==========================================================
        % Save GUI outputs
        %==========================================================
        setappdata( ...
            fig, ...
            'last_save_outputs', ...
            struct( ...
                'invalid_cells', invalid_cells, ...
                'valid_cells', valid_cells, ...
                'orig2new', orig2new, ...
                'DF_sg', DF_sg_selected, ...
                'DF_raw', DF_raw_selected, ...
                'F0', F0_selected, ...
                'noise_est', noise_est_selected, ...
                'Raster', Raster_selected, ...
                'Acttmp2', {Acttmp2_selected}, ...
                'MAct', MAct_selected, ...
                'thresholds', thresholds_selected, ...
                'opts', getappdata(fig,'opts'), ...
                'isort1_plane', isort1_selected, ...
                'isort2_plane', isort2_selected, ...
                'Sm_plane', Sm_selected, ...
                'isort_motion_plane', isort_motion_selected, ...
                'summary', summary));
        if ishghandle(fig)
            uiresume(fig);
        end
        return;
    end
    %==============================================================
    % NORMAL MODE
    %
    % On arrive ici après validation explicite OU après auto-validation
    % d'un reprocessing déclenché par clear_outputs_requested.
    %==============================================================
    [ ...
        invalid_cells, ...
        valid_cells, ...
        DF, ...
        F0, ...
        noise_est, ...
        Raster, ...
        Acttmp2, ...
        MAct, ...
        thresholds, ...
        opts, ...
        summary ...
    ] = ...
        save_peak_matrix( ...
            fig, ...
            synchronous_frames);
    % Confirmer : retrier le DF final avec les cellules acceptees.
    [isort1_selected,isort2_selected,Sm_selected] = ...
        get_confirmed_peak_sort(fig,valid_cells,DF(valid_cells,:));
    isort_motion_selected = ...
        get_confirmed_motion_sort(fig,valid_cells,DF(valid_cells,:));
    %==============================================================
    % Table sélection
    %==============================================================
    try
        update_cell_selection_summary( ...
            fig, ...
            valid_cells);
    catch ME
        warning( ...
            ['Impossible de mettre à jour le tableau ' ...
             'de sélection : %s'], ...
            ME.message);
    end
    %==============================================================
    % DF RAW sélectionné
    %==============================================================
    DF_raw_all = ...
        getappdata( ...
            fig, ...
            'DF_raw');
    if ~isempty(valid_cells) && ~isempty(DF_raw_all)
        DF_raw_selected = DF_raw_all(valid_cells,:);
    else
        DF_raw_selected = [];
    end
    %==============================================================
    % orig2new
    %==============================================================
    orig2new = ...
        nan( ...
            max( ...
                [valid_cells(:); 1]), ...
            1);
    if ~isempty(valid_cells)
        orig2new(valid_cells) = ...
            1:numel(valid_cells);
    end
    %==============================================================
    % Acttmp2 toujours colonne
    %==============================================================
    if iscell(Acttmp2) && ...
            size(Acttmp2,2) > 1
        Acttmp2 = ...
            reshape( ...
                Acttmp2, ...
                [], ...
                1);
    end
    %==============================================================
    % Save GUI outputs
    %==============================================================
    setappdata( ...
        fig, ...
        'last_save_outputs', ...
        struct( ...
            'invalid_cells', invalid_cells, ...
            'valid_cells', valid_cells, ...
            'orig2new', orig2new, ...
            'DF_sg', DF, ...
            'DF_raw', DF_raw_all, ...
            'F0', F0, ...
            'noise_est', noise_est, ...
            'Raster', Raster, ...
            'Acttmp2', {Acttmp2}, ...
            'MAct', MAct, ...
            'thresholds', thresholds, ...
            'opts', opts, ...
            'isort1_plane', isort1_selected, ...
            'isort2_plane', isort2_selected, ...
            'Sm_plane', Sm_selected, ...
            'isort_motion_plane', isort_motion_selected, ...
            'summary', summary));
    if ishghandle(fig)
        uiresume(fig);
    end
end
%% ===================== COMMENT =====================
function edit_peak_detection_comment(fig)
    if isempty(fig) || ...
            ~ishghandle(fig)
        return;
    end
    current_comment = '';
    if isappdata(fig,'comment')
        current_comment = getappdata(fig,'comment');
    end
    if isstring(current_comment)
        current_comment = char(current_comment);
    elseif iscell(current_comment) && ~isempty(current_comment)
        current_comment = current_comment{1};
    end
    if isempty(current_comment)
        current_comment = '';
    end
    answer = ...
        inputdlg( ...
            'Commentaire :', ...
            'Modifier le commentaire', ...
            [8 70], ...
            {current_comment});
    % Cancel : ne rien modifier.
    if isempty(answer)
        return;
    end
    new_comment = answer{1};
    if isempty(new_comment)
        new_comment = '';
    end
    if isstring(new_comment)
        new_comment = char(new_comment);
    end
    comment_changed = ...
        ~strcmp( ...
            char(string(current_comment)), ...
            char(string(new_comment)));
    setappdata( ...
        fig, ...
        'comment', ...
        new_comment);
    if comment_changed
        setappdata( ...
            fig, ...
            'comment_modified', ...
            true);
    end
    hComment = ...
        findobj( ...
            fig, ...
            'Tag', ...
            'txt_comment');
    if ~isempty(hComment) && ...
            ishghandle(hComment)
        if isempty(new_comment)
            display_comment = 'Aucun commentaire';
        else
            display_comment = new_comment;
        end
        set( ...
            hComment, ...
            'String', ...
            display_comment);
    end
    % Ne pas toucher au commentaire du recap en changeant celui de detection.
    update_population_action_buttons(fig);
    drawnow;
end
%% ===================== LISTE DES TRACES INDIVIDUELLES =====================
function add_current_cell_trace_to_list(tuner_fig)
    % Le bouton capture un instantane de la trace actuellement affichee.
    % Les ajouts suivants n'alterent pas les traces deja memorisees.
    if isempty(tuner_fig) || ~ishghandle(tuner_fig) || ...
            ~isappdata(tuner_fig,'cell_id') || ...
            ~isappdata(tuner_fig,'DF_sg')
        return;
    end
    cid = getappdata(tuner_fig,'cell_id');
    DF = getappdata(tuner_fig,'DF_sg');
    if isempty(cid) || ~isscalar(cid) || ~isfinite(cid) || ...
            cid ~= round(cid) || cid < 1 || cid > size(DF,1)
        return;
    end
    fs_plane = getappdata(tuner_fig,'fs_plane');
    fs_motion = getappdata(tuner_fig,'fs_motion');
    plane = getappdata(tuner_fig,'plane');
    if isempty(fs_plane) || ~isfinite(fs_plane) || fs_plane <= 0 || ...
            isempty(fs_motion) || ~isfinite(fs_motion) || fs_motion <= 0
        return;
    end
    opts = getappdata(tuner_fig,'opts');
    x = tuner_display_trace(DF(cid,:),opts);
    if strcmp(opts.detection_mode,'deconvolution')
        [~,event_frames,event_counts] = find(opts.cascade_counts(cid,:));
        event_label = 'PA / image';
    else
        event_frames = getappdata(tuner_fig,'auto_peaks');
        event_counts = ones(size(event_frames));
        event_label = 'Pics';
    end
    t = (plane-1)/fs_motion + (0:numel(x)-1)/fs_plane;
    if isempty(x), return; end

    threshold = NaN;
    if isappdata(tuner_fig,'seuil_detection_last')
        value = getappdata(tuner_fig,'seuil_detection_last');
        if isnumeric(value) && isscalar(value) && isfinite(value)
            threshold = double(value);
        end
    end

    is_electroporated = false;
    ep = getappdata(tuner_fig,'electroporated_indices');
    if ~isempty(ep)
        is_electroporated = any(double(ep(:)) == cid);
    end
    if is_electroporated
        cell_type_label = 'Electroporated';
        label_color = [0.10 0.30 0.90];
    else
        cell_type_label = 'GCaMP';
        label_color = [0.05 0.55 0.15];
    end
    iscell_label = '';
    if isappdata(tuner_fig,'iscell_idx_display')
        ids = getappdata(tuner_fig,'iscell_idx_display');
        if cid <= numel(ids) && isfinite(ids(cid))
            iscell_label = sprintf(' | iscell %d',round(ids(cid))-1);
        end
    end
    label = sprintf('Cellule Combined %d%s | %s', ...
        cid,iscell_label,cell_type_label);
    % La normalisation ne concerne QUE la figure de comparaison :
    % les traces DF/F originales, le tuner et la detection restent intacts.
    % Une amplitude positive maximale correspond a 1 pour chaque cellule.
    finite_x = x(isfinite(x));
    if isempty(finite_x)
        norm_factor = 1;
        norm_min = 0;
    else
        norm_factor = max(finite_x);
        if ~isfinite(norm_factor) || norm_factor <= 0
            % Repli pour une trace sans pic positif.
            norm_factor = max(abs(finite_x));
        end
        if ~isfinite(norm_factor) || norm_factor <= 0
            norm_factor = 1;
        end
        norm_min = min(finite_x) / norm_factor;
    end
    source_ax = getappdata(tuner_fig,'ax1');
    x_range = [t(1) max(t(end),t(1)+1/fs_plane)];
    if ~isempty(source_ax) && isgraphics(source_ax,'axes')
        x_range = xlim(source_ax);
    end
    bad_segs = getappdata(tuner_fig,'bad_segs_time');
    stim_segs = getappdata(tuner_fig,'stim_segs_time');
    item = struct('cell_id',cid,'label',label,'label_color',label_color, ...
        't',t,'x',x,'threshold',threshold, ...
        'event_frames',event_frames,'event_counts',event_counts,'event_label',event_label, ...
        'norm_factor',norm_factor,'norm_min',norm_min, ...
        'bad_segs',bad_segs,'stim_segs',stim_segs, ...
        'source_xlim',x_range);

    list_fig = getappdata(tuner_fig,'cell_trace_list_figure');
    if isempty(list_fig) || ~isgraphics(list_fig,'figure')
        scr = get(groot,'ScreenSize');
        % Fenetre horizontale large mais plus compacte verticalement.
        % Largeur inchangee (~88 %% de l'ecran, max. 1800 px).
        % Hauteur reduite (~45 %% de l'ecran, entre 320 et 480 px) ;
        % la liste reste defilable pour garder les traces lisibles.
        fw = min(1800,max(600,round(0.88*scr(3))));
        fh = min(480,max(320,round(0.45*scr(4))));
        list_fig = figure( ...
            'Name','Liste des traces individuelles', ...
            'NumberTitle','off','Color',[0.97 0.97 0.98], ...
            'Units','pixels', ...
            'Position',[max(1,scr(1)+(scr(3)-fw)/2) ...
                        max(1,scr(2)+(scr(4)-fh)/2) fw fh], ...
            'Tag','fig_cell_trace_list');
        % La liste reste au premier plan lorsque le tuner reprend le focus.
        % Fenetre non modale : les cellules restent navigables dans le tuner.
        set_secondary_figure_always_on_top(list_fig,true);
        trace_panel = uipanel( ...
            'Parent',list_fig,'Units','normalized', ...
            'Position',[0.025 0.065 0.915 0.855], ...
            'BorderType','none','BackgroundColor',[1 1 1], ...
            'Tag','panel_added_cell_traces');
        uicontrol( ...
            'Parent',list_fig,'Style','text', ...
            'Units','normalized','Position',[0.035 0.932 0.88 0.045], ...
            'String','Traces ajoutées : 0', ...
            'HorizontalAlignment','left','FontWeight','bold', ...
            'FontSize',11,'BackgroundColor',[0.97 0.97 0.98], ...
            'Tag','txt_added_cell_trace_count');
        uicontrol( ...
            'Parent',list_fig,'Style','slider', ...
            'Units','normalized','Position',[0.949 0.070 0.025 0.850], ...
            'Min',1,'Max',2,'Value',2,'Enable','off', ...
            'Tag','slider_added_cell_traces', ...
            'TooltipString','Defiler dans la liste des traces', ...
            'Callback',@(src,~) scroll_cell_trace_list(list_fig,src));
        setappdata(list_fig,'cell_trace_list_items',item([]));
        setappdata(list_fig,'cell_trace_list_first',1);
        setappdata(list_fig,'cell_trace_list_xlim',x_range);
        setappdata(list_fig,'cell_trace_list_redrawing',false);
        set(list_fig,'SizeChangedFcn', ...
            @(src,~) refresh_cell_trace_list(src,false));
        setappdata(tuner_fig,'cell_trace_list_figure',list_fig);
    end
    items = getappdata(list_fig,'cell_trace_list_items');
    items(end+1) = item;
    setappdata(list_fig,'cell_trace_list_items',items);
    % Afficher automatiquement la derniere trace en bas de la liste.
    refresh_cell_trace_list(list_fig,true);
    figure(list_fig);
    % Reappliquer aussi lorsque la liste existante est reutilisee.
    set_secondary_figure_always_on_top(list_fig,true);
end

function scroll_cell_trace_list(list_fig,slider)
    if isempty(list_fig) || ~isgraphics(list_fig,'figure'), return; end
    items = getappdata(list_fig,'cell_trace_list_items');
    panel = findobj(list_fig,'Tag','panel_added_cell_traces');
    if isempty(items) || isempty(panel), return; end
    panel_pos = getpixelposition(panel);
    n_visible = min(numel(items),max(1,floor(panel_pos(4)/165)));
    max_first = max(1,numel(items)-n_visible+1);
    first = max_first-round(get(slider,'Value'))+1;
    setappdata(list_fig,'cell_trace_list_first',max(1,min(max_first,first)));
    refresh_cell_trace_list(list_fig,false);
end

function refresh_cell_trace_list(list_fig,show_latest)
    if ~isgraphics(list_fig,'figure') || ...
            (isappdata(list_fig,'cell_trace_list_redrawing') && ...
             getappdata(list_fig,'cell_trace_list_redrawing'))
        return;
    end
    items = getappdata(list_fig,'cell_trace_list_items');
    panel = findobj(list_fig,'Tag','panel_added_cell_traces');
    if isempty(items) || isempty(panel) || ~isgraphics(panel), return; end
    setappdata(list_fig,'cell_trace_list_redrawing',true);
    cleanup = onCleanup(@() setappdata_if_valid( ...
        list_fig,'cell_trace_list_redrawing',false)); %#ok<NASGU>
    old_axes = findall(panel,'Type','axes');
    x_range = getappdata(list_fig,'cell_trace_list_xlim');
    if ~isempty(old_axes) && isgraphics(old_axes(1),'axes')
        old_range = xlim(old_axes(1));
        if numel(old_range) == 2 && all(isfinite(old_range)) && ...
                old_range(2) > old_range(1)
            x_range = old_range;
        end
    end
    delete(old_axes);
    setappdata(list_fig,'cell_trace_list_xlim',x_range);

    panel_pos = getpixelposition(panel);
    n_total = numel(items);
    n_visible = min(n_total,max(1,floor(panel_pos(4)/165)));
    max_first = max(1,n_total-n_visible+1);
    if show_latest
        first = max_first;
    else
        first = getappdata(list_fig,'cell_trace_list_first');
        if isempty(first), first = 1; end
        first = max(1,min(max_first,round(first)));
    end
    setappdata(list_fig,'cell_trace_list_first',first);
    slider = findobj(list_fig,'Tag','slider_added_cell_traces');
    if ~isempty(slider) && isgraphics(slider)
        if max_first > 1
            set(slider,'Min',1,'Max',max_first, ...
                'Value',max_first-first+1, ...
                'SliderStep',[1/(max_first-1) min(1,3/(max_first-1))], ...
                'Enable','on');
        else
            set(slider,'Min',1,'Max',2,'Value',2,'Enable','off');
        end
    end
    lbl = findobj(list_fig,'Tag','txt_added_cell_trace_count');
    if ~isempty(lbl) && isgraphics(lbl)
        set(lbl,'String',sprintf( ...
            'Traces ajoutées : %d  |  Max = 1 par cellule (normalisé)',n_total));
    end
    % Meme echelle verticale pour TOUTES les traces, y compris lorsque
    % la liste est defilee : pic maximal normalise a 1 pour chaque cellule.
    % Etendre seulement le bas si une trace possede des creux negatifs.
    norm_lows = [items.norm_min];
    norm_lows = norm_lows(isfinite(norm_lows));
    shared_ymin = -0.15;
    if ~isempty(norm_lows)
        shared_ymin = min(shared_ymin,min(norm_lows)-0.05);
    end
    shared_ylim = [shared_ymin 1.12];
    event_max = 1;
    for k = 1:numel(items)
        event_max = max([event_max; items(k).event_counts(:)]);
    end
    row_h = panel_pos(4)/n_visible;
    h_axes = gobjects(2,n_visible);
    for j = 1:n_visible
        k = first+j-1;
        item = items(k);
        bottom = panel_pos(4)-j*row_h;
        width = max(60,panel_pos(3)-88);
        event_height = max(18,round(0.19*row_h));
        trace_bottom = 36 + event_height + 8;
        h_ax = axes('Parent',panel,'Units','pixels', ...
            'Position',[66 bottom+trace_bottom width max(24,row_h-trace_bottom-25)], ...
            'Box','on','FontSize',9, ...
            'Tag','ax_added_cell_trace');
        h_axes(1,j) = h_ax;
        y_norm = item.x / item.norm_factor;
        plot(h_ax,item.t,y_norm,'k-','LineWidth',0.9);
        hold(h_ax,'on');
        if isfinite(item.threshold)
            plot(h_ax,[item.t(1) item.t(end)], ...
                [item.threshold item.threshold]/item.norm_factor,':', ...
                'Color',[0.7 0.1 0.1],'LineWidth',1);
        end
        ylabel(h_ax,'\DeltaF/F norm.');
        title(h_ax,sprintf('%d. %s',k,item.label), ...
            'Interpreter','none','Color',item.label_color, ...
            'FontSize',10,'FontWeight','bold');
        set(h_ax,'XTickLabel',[]);
        events_ax = axes('Parent',panel,'Units','pixels', ...
            'Position',[66 bottom+36 width event_height], ...
            'Box','on','FontSize',8,'Tag','ax_added_cell_events');
        h_axes(2,j) = events_ax;
        if ~isempty(item.event_frames)
            stem(events_ax,item.t(item.event_frames),item.event_counts, ...
                'Marker','none','Color',[0.12 0.30 0.55]);
        end
        ylim(events_ax,[0 event_max*1.1]);
        set(events_ax,'YTick',[0 event_max]);
        ylabel(events_ax,item.event_label);
        if j == n_visible
            xlabel(events_ax,'Time (s)');
        else
            set(events_ax,'XTickLabel',[]);
        end
        % Meme maximum et meme echelle Y sur chaque sous-graphe.
        ylim(h_ax,shared_ylim);
        set(h_ax,'YTick',[0 0.5 1]);
        % Conserver les bandes d'artefacts et de stimulation, comme dans
        % la trace source, sans perturber l'echelle temporelle.
        if ~isempty(item.stim_segs)
            h_stim = create_stim_patch(h_ax,item.stim_segs);
            if ~isempty(h_stim) && isgraphics(h_stim)
                uistack(h_stim,'bottom');
            end
        end
        if ~isempty(item.bad_segs)
            create_badframe_patch(h_ax,item.bad_segs);
        end
        hold(h_ax,'off');
    end
    if numel(h_axes)>1
        linkaxes(h_axes(:),'x');
    end
    if numel(x_range)==2 && all(isfinite(x_range)) && ...
            x_range(2)>x_range(1)
        xlim(h_axes(1),x_range);
    end
end

%% ===================== GUI DISPLAY =====================
function refresh_data(fig)
    DF      = getappdata(fig,'DF_sg');
    F0      = getappdata(fig,'F0');
    cell_id = getappdata(fig,'cell_id');
    ax   = getappdata(fig,'ax1');
    axF0 = getappdata(fig,'axF0');
    hBad = [];
    if isappdata(fig,'hBadPatch_ax1')
        hBad = getappdata(fig,'hBadPatch_ax1');
    end
    hStim = [];
    if isappdata(fig,'hStimPatch_ax1')
        hStim = getappdata(fig,'hStimPatch_ax1');
    end
    kids = allchild(ax);
    %==============================================================
    % Ne conserver que le curseur TEMPOREL COMMUN.
    %==============================================================
    hSharedCursor = getappdata(fig,'shared_movie_cursor');
    keep_kids = false(size(kids));
    if ~isempty(hBad) && isgraphics(hBad)
        keep_kids = keep_kids | (kids == hBad);
    end
    if ~isempty(hStim) && isgraphics(hStim)
        keep_kids = keep_kids | (kids == hStim);
    end
    if ~isempty(hSharedCursor) && isgraphics(hSharedCursor)
        keep_kids = keep_kids | (kids == hSharedCursor);
    end
    delete( ...
        kids(~keep_kids));
    hBadF0 = [];
    if isappdata(fig,'hBadPatch_axF0')
        hBadF0 = ...
            getappdata(fig,'hBadPatch_axF0');
    end
    hStimF0 = [];
    if isappdata(fig,'hStimPatch_axF0')
        hStimF0 = getappdata(fig,'hStimPatch_axF0');
    end
    kidsF0 = allchild(axF0);
    hSharedF0 = getappdata(fig,'shared_movie_cursor_f0');
    keepF0 = false(size(kidsF0));
    if ~isempty(hBadF0) && isgraphics(hBadF0)
        keepF0 = keepF0 | (kidsF0 == hBadF0);
    end
    if ~isempty(hStimF0) && isgraphics(hStimF0)
        keepF0 = keepF0 | (kidsF0 == hStimF0);
    end
    if ~isempty(hSharedF0) && isgraphics(hSharedF0)
        keepF0 = keepF0 | (kidsF0 == hSharedF0);
    end
    delete(kidsF0(~keepF0));
    %==============================================================
    % TRACE DF
    %==============================================================
    opts = getappdata(fig,'opts');
    use_cascade = strcmp(opts.detection_mode,'deconvolution');
    x = tuner_display_trace(DF(cell_id,:),opts);
    T = numel(x);
    fs_plane = ...
        getappdata(fig,'fs_plane');
    fs_motion = ...
        getappdata(fig,'fs_motion');
    plane = ...
        getappdata(fig,'plane');
    plane_time_offset = ...
        (plane - 1) / ...
        fs_motion;
    t = ...
        plane_time_offset + ...
        (0:T-1) / fs_plane;
    if T > 1
        xlim(ax,[0 t(end)]);
    else
        xlim( ...
            ax, ...
            [0 max(1/fs_plane, plane_time_offset + 1/fs_plane)]);
    end
    plot( ...
        ax, ...
        t, ...
        x, ...
        'k-');
    hold(ax,'on');
    if use_cascade
        set(ax,'XTickLabel',[]);
        xlabel(ax,'');
        set(axF0,'XTickLabelMode','auto');
        xlabel(axF0,'Time (s)');
    else
        peak_frames = getappdata(fig,'auto_peaks');
        if islogical(peak_frames)
            peak_frames = find(peak_frames);
        end
        peak_frames = peak_frames(peak_frames >= 1 & peak_frames <= T & ...
            peak_frames == fix(peak_frames));
        if ~isempty(peak_frames)
            plot(ax,t(peak_frames),x(peak_frames),'r*','MarkerSize',7, ...
                'LineStyle','none','HitTest','off','PickableParts','none');
        end
        set(ax,'XTickLabelMode','auto','XTickMode','auto');
        xlabel(ax,'Time (s)');
    end
    if use_cascade
        f0 = full(opts.cascade_counts(cell_id,:));
    elseif ~isempty(F0) && ...
            cell_id >= 1 && ...
            cell_id <= size(F0,1)
        f0 = ...
            F0(cell_id,:);
    else
        f0 = [];
    end
    if ~isempty(f0)
        f0 = ...
            f0(:).';
        L = ...
            min( ...
                numel(t), ...
                numel(f0));
        t_f0 = ...
            t(1:L);
        f0 = ...
            f0(1:L);
        if T > 1
            xlim(axF0,[0 t(end)]);
        else
            xlim( ...
                axF0, ...
                [0 max(1/fs_plane, plane_time_offset + 1/fs_plane)]);
        end
        if use_cascade
            event_frames = find(f0 > 0);
            stem(axF0,t_f0(event_frames),f0(event_frames),'Marker','none');
        else
            plot(axF0,t_f0,f0,'b-');
        end
        % Echelle Y independante, ajustee a la cellule courante.
        % Les NaN/Inf ne doivent pas fausser les bornes.
        f0_finite = f0(isfinite(f0));
        if isempty(f0_finite)
            ylim(axF0,[-1 1]);
        else
            f0_min = min(f0_finite);
            f0_max = max(f0_finite);
            f0_span = f0_max - f0_min;
            if f0_span <= 0
                f0_pad = max(0.05*abs(f0_min),1e-3);
            else
                f0_pad = 0.08*f0_span;
            end
            ylim(axF0,[f0_min-f0_pad f0_max+f0_pad]);
        end
        if ~isempty(hBadF0) && ...
                isgraphics(hBadF0) && ...
                isappdata(fig,'bad_segs_time')
            bad_segs_time = ...
                getappdata( ...
                    fig, ...
                    'bad_segs_time');
            update_badframe_patch( ...
                hBadF0, ...
                bad_segs_time, ...
                ylim(axF0));
            uistack( ...
                hBadF0, ...
                'bottom');
        end
        update_single_stim_patch(fig,'hStimPatch_axF0',axF0);
        if use_cascade
            ylim(axF0,[0 max(1,max(f0)*1.1)]);
            ylabel(axF0,'PA / image');
        else
            ylabel(axF0,'F0');
        end
    else
        cla(axF0);
        text( ...
            axF0, ...
            0.5, ...
            0.5, ...
            'F0 indisponible', ...
            'Units','normalized', ...
            'HorizontalAlignment','center');
        set( ...
            axF0, ...
            'XTickLabel',[]);
    end
    %==============================================================
    % LIBELLES
    %==============================================================
    ylabel(ax,'\DeltaF/F (SavGol)');
    %==============================================================
    % SEUIL
    %==============================================================
    if isappdata(fig,'seuil_detection_last')
        seuil_detection = ...
            getappdata( ...
                fig, ...
                'seuil_detection_last');
        if isfinite(seuil_detection)
            if T > 1
                x_end = ...
                    t(end);
            else
                x_end = ...
                    plane_time_offset + ...
                    1/fs_plane;
            end
            plot( ...
                ax, ...
                [plane_time_offset x_end], ...
                [seuil_detection seuil_detection], ...
                ':', ...
                'Color',[.7 .1 .1], ...
                'LineWidth',1);
        end
    end
    %==============================================================
    % ECHELLE VERTICALE AUTOMATIQUE DE LA CELLULE COURANTE
    %
    % Inclure toutes les valeurs finies de DF et le seuil de
    % detection (s'il est affiche), sans tronquer les grands pics.
    % Fixer YLim a chaque changement de cellule : l'ancienne echelle
    % ne doit pas etre reutilisee pour la cellule suivante.
    %==============================================================
    y_values = x(isfinite(x));
    if isappdata(fig,'seuil_detection_last')
        threshold_display = getappdata(fig,'seuil_detection_last');
        if isscalar(threshold_display) && ...
                isfinite(threshold_display)
            y_values(end+1) = threshold_display;
        end
    end
    if isempty(y_values)
        ylim(ax,[-1 1]);
    else
        y_min = min(y_values);
        y_max = max(y_values);
        y_span = y_max - y_min;
        if y_span <= 0
            % Trace constante : assurer une hauteur visible.
            padding = max(0.1 * abs(y_min),1e-3);
            ylim(ax,[y_min-padding y_max+padding]);
        else
            % Une marge haute plus grande laisse aussi respirer les pics.
            ylim(ax,[y_min-0.10*y_span y_max+0.15*y_span]);
        end
    end
    % Adapter les zones des frames exclues a la NOUVELLE echelle,
    % et les garder derriere la trace et les marqueurs de pics.
    if ~isempty(hBad) && ...
            isgraphics(hBad) && ...
            isappdata(fig,'bad_segs_time')
        update_badframe_patch( ...
            hBad, ...
            getappdata(fig,'bad_segs_time'), ...
            ylim(ax));
        uistack(hBad,'bottom');
    end
    update_single_stim_patch(fig,'hStimPatch_ax1',ax);
    %==============================================================
    % MODE VIEWER
    %==============================================================
    viewer_mode = ...
        isappdata(fig,'viewer_mode') && ...
        getappdata(fig,'viewer_mode');
    %==============================================================
    % CELLULE ÉLECTROPORÉE
    %==============================================================
    is_electroporated_cell = ...
        false;
    if isappdata(fig,'electroporated_indices')
        electroporated_indices = ...
            getappdata( ...
                fig, ...
                'electroporated_indices');
        if ~isempty(electroporated_indices)
            electroporated_indices = ...
                electroporated_indices(:);
            electroporated_indices = ...
                electroporated_indices( ...
                    isfinite( ...
                        electroporated_indices));
            is_electroporated_cell = ...
                any( ...
                    round(electroporated_indices) == ...
                    round(cell_id));
        end
    end
    electroporated_y = 0.95;
    if use_cascade
        % En déconvolution, le score de tri est l'opposé du bruit CASCADE.
        quality = getappdata(fig,'score_quality');
        noise_label = 'Bruit CASCADE indisponible';
        if cell_id <= numel(quality) && isfinite(quality(cell_id))
            noise_label = sprintf('Bruit CASCADE : %.3g %% ΔF/F / √Hz',-quality(cell_id));
        end
        hNoise = text(ax,0.985,0.98,noise_label,'Units','normalized', ...
            'HorizontalAlignment','right','VerticalAlignment','top', ...
            'Interpreter','none','BackgroundColor','w','Margin',2, ...
            'HitTest','off','PickableParts','none','Tag','txt_cascade_noise');
        electroporated_y = hNoise.Extent(2) - 0.02;
    end
    if is_electroporated_cell
        text( ...
            ax, ...
            0.72, ...
            electroporated_y, ...
            'ÉLECTROPORÉE', ...
            'Units','normalized', ...
            'Color',[0.1 0.2 0.9], ...
            'FontWeight','bold', ...
            'FontSize',12, ...
            'VerticalAlignment','top', ...
            'BackgroundColor',[1 1 1 0.6], ...
            'Margin',4);
    end
    %==============================================================
    % STATUT CELLULE
    %==============================================================
    label_txt = '';
    label_color = [0 0 0];
    %==============================================================
    % VIEWER :
    % reconstruire raison d'exclusion à partir des données sauvegardées
    %==============================================================
    if viewer_mode
    %==========================================================
    % Statuts sauvegardés
    %==========================================================
    manual_status = ...
        getappdata( ...
            fig, ...
            'manual_status');
    cutoff_status = ...
        getappdata( ...
            fig, ...
            'cutoff_status');
    valid_cells_saved = [];
    if isappdata(fig,'valid_cells_saved')
        valid_cells_saved = ...
            getappdata( ...
                fig, ...
                'valid_cells_saved');
    end
    is_valid_saved = ...
        false;
    if ~isempty(valid_cells_saved)
        valid_cells_saved = ...
            round( ...
                double( ...
                    valid_cells_saved(:)));
        is_valid_saved = ...
            any( ...
                valid_cells_saved == cell_id);
    end
    %==========================================================
    % 1. DÉCISION MANUELLE
    % Priorité absolue
    %==========================================================
    if cell_id <= numel(manual_status) && ...
            manual_status(cell_id) == -1
        label_txt = ...
            'CELLULE EXCLUE (manuel)';
        label_color = ...
            [0.85 0.1 0.1];
    elseif cell_id <= numel(manual_status) && ...
            manual_status(cell_id) == +1
        label_txt = ...
            'CELLULE CONSERVÉE (manuel)';
        label_color = ...
            [0.1 0.6 0.1];
    %==========================================================
    % 2. CELLULE CONSERVÉE
    %==========================================================
    elseif is_valid_saved
        label_txt = ...
            'CELLULE CONSERVÉE';
        label_color = ...
            [0.1 0.6 0.1];
    %==========================================================
    % 3. CELLULE EXCLUE AUTOMATIQUEMENT
    %==========================================================
    else
        reasons = {};
        n_peaks_current = ...
            NaN;
        if isappdata(fig,'n_peaks_all')
            n_peaks_all = ...
                getappdata( ...
                    fig, ...
                    'n_peaks_all');
            if ~isempty(n_peaks_all) && ...
                    cell_id <= numel(n_peaks_all)
                n_peaks_current = ...
                    n_peaks_all(cell_id);
            end
        end
        opts = ...
            getappdata( ...
                fig, ...
                'opts');
        %------------------------------------------------------
        % Nombre de pics
        %------------------------------------------------------
        if isfinite(n_peaks_current)
            if n_peaks_current == 0
                reasons{end+1} = ...
                    '0 pics';
            elseif n_peaks_current < ...
                    opts.min_n_peaks_cutoff
                reasons{end+1} = ...
                    sprintf( ...
                        'pics %d < %d', ...
                        n_peaks_current, ...
                        opts.min_n_peaks_cutoff);
            end
        end
        %------------------------------------------------------
        % Taille du masque
        %------------------------------------------------------
        if isappdata(fig,'mask_sizes')
            mask_sizes = ...
                getappdata( ...
                    fig, ...
                    'mask_sizes');
            if ~isempty(mask_sizes) && ...
                    cell_id <= numel(mask_sizes) && ...
                    isfinite(mask_sizes(cell_id)) && ...
                    mask_sizes(cell_id) < opts.min_mask_um2
                reasons{end+1} = ...
                    sprintf( ...
                        'masque %.1f < %.1f um²', ...
                        mask_sizes(cell_id), ...
                        opts.min_mask_um2);
            end
        end
        %------------------------------------------------------
        % Connectivité
        %------------------------------------------------------
        if isappdata(fig,'mask_connectivity_ratio')
            mask_connectivity_ratio = ...
                getappdata( ...
                    fig, ...
                    'mask_connectivity_ratio');
            if ~isempty(mask_connectivity_ratio) && ...
                    cell_id <= numel(mask_connectivity_ratio) && ...
                    isfinite(mask_connectivity_ratio(cell_id)) && ...
                    mask_connectivity_ratio(cell_id) < ...
                    opts.min_mask_connectivity
                reasons{end+1} = ...
                    sprintf( ...
                        'connectivité %.2f < %.2f', ...
                        mask_connectivity_ratio(cell_id), ...
                        opts.min_mask_connectivity);
            end
        end
        %------------------------------------------------------
        % Si cutoff_status dit rejetée mais qu'on n'arrive pas
        % à reconstruire le critère
        %------------------------------------------------------
        if isempty(reasons) && ...
                cell_id <= numel(cutoff_status) && ...
                cutoff_status(cell_id) == -1
            reasons{end+1} = ...
                'cutoff';
        end
        %------------------------------------------------------
        % Texte final
        %------------------------------------------------------
        if isempty(reasons)
            label_txt = ...
                'CELLULE EXCLUE';
        else
            label_txt = ...
                sprintf( ...
                    'CELLULE EXCLUE (%s)', ...
                    strjoin( ...
                        reasons, ...
                        ', '));
        end
        label_color = ...
            [0.85 0.1 0.1];
    end
    %==============================================================
    % MODE NORMAL
    %==============================================================
    else
        manual_status = ...
            getappdata( ...
                fig, ...
                'manual_status');
        cutoff_status = ...
            getappdata( ...
                fig, ...
                'cutoff_status');
        n_peaks_all = [];
        if isappdata(fig,'n_peaks_all')
            n_peaks_all = ...
                getappdata( ...
                    fig, ...
                    'n_peaks_all');
        end
        %==========================================================
        % MANUEL : priorité absolue
        %==========================================================
        if cell_id <= numel(manual_status) && ...
                manual_status(cell_id) == +1
            label_txt = ...
                'CELLULE CONSERVÉE (manuel)';
            label_color = ...
                [0.1 0.6 0.1];
        elseif cell_id <= numel(manual_status) && ...
                manual_status(cell_id) == -1
            label_txt = ...
                'CELLULE EXCLUE (manuel)';
            label_color = ...
                [0.85 0.1 0.1];
        %==========================================================
        % CUTOFF
        %==========================================================
        elseif cell_id <= numel(cutoff_status) && ...
                cutoff_status(cell_id) == -1
            reasons = {};
            opts = ...
                getappdata( ...
                    fig, ...
                    'opts');
            %------------------------------------------------------
            % Pics
            %------------------------------------------------------
            if ~isempty(n_peaks_all) && ...
                    cell_id <= numel(n_peaks_all)
                n_peaks_current = ...
                    n_peaks_all(cell_id);
                if n_peaks_current == 0
                    reasons{end+1} = ...
                        '0 pics';
                elseif n_peaks_current < ...
                        opts.min_n_peaks_cutoff
                    reasons{end+1} = ...
                        sprintf( ...
                            'pics < %d', ...
                            opts.min_n_peaks_cutoff);
                end
            end
            %------------------------------------------------------
            % Taille masque
            %------------------------------------------------------
            if isappdata(fig,'mask_sizes')
                mask_sizes = ...
                    getappdata( ...
                        fig, ...
                        'mask_sizes');
                if ~isempty(mask_sizes) && ...
                        cell_id <= numel(mask_sizes) && ...
                        isfinite(mask_sizes(cell_id)) && ...
                        mask_sizes(cell_id) < opts.min_mask_um2
                    reasons{end+1} = ...
                        sprintf( ...
                            'masque %.1f < %.1f um²', ...
                            mask_sizes(cell_id), ...
                            opts.min_mask_um2);
                end
            end
            %------------------------------------------------------
            % Connectivité
            %------------------------------------------------------
            if isappdata(fig,'mask_connectivity_ratio')
                mask_connectivity_ratio = ...
                    getappdata( ...
                        fig, ...
                        'mask_connectivity_ratio');
                if ~isempty(mask_connectivity_ratio) && ...
                        cell_id <= numel(mask_connectivity_ratio) && ...
                        isfinite(mask_connectivity_ratio(cell_id)) && ...
                        mask_connectivity_ratio(cell_id) < ...
                        opts.min_mask_connectivity
                    reasons{end+1} = ...
                        sprintf( ...
                            'connectivité %.2f < %.2f', ...
                            mask_connectivity_ratio(cell_id), ...
                            opts.min_mask_connectivity);
                end
            end
            if isempty(reasons)
                label_txt = ...
                    'CELLULE EXCLUE (cutoff)';
            else
                label_txt = ...
                    sprintf( ...
                        'CELLULE EXCLUE (%s)', ...
                        strjoin( ...
                            reasons, ...
                            ', '));
            end
            label_color = ...
                [0.85 0.1 0.1];
        elseif cell_id <= numel(cutoff_status) && ...
                cutoff_status(cell_id) == +1
            label_txt = ...
                'CELLULE CONSERVÉE';
            label_color = ...
                [0.1 0.6 0.1];
        elseif ~isempty(n_peaks_all) && ...
                cell_id <= numel(n_peaks_all) && ...
                n_peaks_all(cell_id) == 0
            label_txt = ...
                'CELLULE EXCLUE (0 pics)';
            label_color = ...
                [0.6 0.6 0.6];
        end
    end
    %==============================================================
    % AFFICHAGE LABEL
    %==============================================================
    if ~isempty(label_txt)
        text( ...
            ax, ...
            0.02, ...
            0.95, ...
            label_txt, ...
            'Units','normalized', ...
            'Color',label_color, ...
            'FontWeight','bold', ...
            'FontSize',12, ...
            'VerticalAlignment','top', ...
            'BackgroundColor',[1 1 1 0.6], ...
            'Margin',4);
    end
    % Les identifiants sont dans le panneau Navigation, pas sur la trace.
    update_navigation_identification(fig);
    % cla()/changements de YLim peuvent detruire ou desynchroniser les
    % bandeaux jaunes : les recreer/ajuster avant le curseur temporel.
    refresh_stim_patches(fig);
    % cla(axF0) peut detruire sa ligne : la recreer au besoin.
    update_shared_movie_cursor(fig,getappdata(fig,'shared_movie_time'));
    % Deplacer uniquement la fleche exterieure sur la ligne courante,
    % sans recalculer ni recolorer les activites du raster.
    update_current_cell_raster_arrow(fig);
    if getappdata(fig,'viewer_mode')
        update_viewer_roi_zoom(fig);
    else
        update_roi_zoom(fig);
    end
    % L'image complete a droite du raster reste toujours non zoomee et
    % suit uniquement le masque de la cellule courante.
    update_viewer_full_mean_image(fig);
    % L'axe ROI est partage avec le film ; l'eventuel ancien handle
    % image est detruit par cla() lors du changement de cellule.
    setappdata(fig,'roi_movie_hImg',[]);
end
%% ===================== TRI DU RASTER : CACHE PAR INDICES ORIGINAUX =====================
function tf = is_valid_peak_permutation(indices,n)
    tf = isnumeric(indices) && isvector(indices) && ...
        numel(indices)==n && all(isfinite(indices(:))) && ...
        all(indices(:)==round(indices(:))) && ...
        isequal(sort(double(indices(:))),(1:n)');
end
function initialize_peak_raster_sort(fig,source_ids,isort1,isort2,Sm,viewer_mode)
    % source_ids est dans le meme ordre que les lignes du DF source.
    source_ids = source_ids(:);
    n = numel(source_ids);
    saved_sort_valid = ...
        is_valid_peak_permutation( ...
            isort1, ...
            n);
    % ==========================================================
    % CALCUL DU TRI
    %
    % Detection :
    %   toujours calculer le tri sur les cellules source.
    %
    % Viewer :
    %   reutiliser isort1 sauvegarde s'il est valide ;
    %   sinon recalculer UNE SEULE FOIS a partir du DF complet
    %   sauvegarde, sans modifier la selection et sans sauvegarder
    %   automatiquement le MAT.
    % ==========================================================
    should_recompute_sort = ...
        n > 0 && ...
        (~viewer_mode || ~saved_sort_valid);
    if should_recompute_sort
        DF = ...
            getappdata( ...
                fig, ...
                'DF_sg');
        ops = ...
            getappdata( ...
                fig, ...
                'ops');
        try
            [isort1,isort2,Sm] = ...
                raster_processing( ...
                    double(DF(source_ids,:)), ...
                    ops);
            if ~is_valid_peak_permutation(isort1,n)
                error( ...
                    'peak_detection_tuner:invalidRecomputedSort', ...
                    ['raster_processing ne renvoie pas une permutation ' ...
                     'isort1 valide.']);
            end
            isort1 = ...
                isort1(:);
            if ~isempty(isort2)
                if is_valid_peak_permutation(isort2,n)
                    isort2 = ...
                        isort2(:);
                else
                    isort2 = [];
                end
            end
            if viewer_mode
                fprintf( ...
                    ['Viewer : isort1 sauvegarde absent ou invalide -> ' ...
                     'tri recalcule en memoire a partir du DF sauvegarde.\n']);
            end
        catch ME
            warning( ...
                'peak_detection_tuner:rasterSort', ...
                ['Tri du raster indisponible (%s). ' ...
                 'Ordre original utilise.'], ...
                ME.message);
            isort1 = ...
                (1:n)';
            isort2 = [];
            Sm = [];
        end
    else
        isort1 = ...
            isort1(:);
        if ~isempty(isort2) && ...
                ~is_valid_peak_permutation(isort2,n)
            isort2 = [];
        end
    end
    % n = 0 : permutation vide.
    if n == 0
        isort1 = ...
            zeros(0,1);
        isort2 = [];
        Sm = [];
    end
    setappdata(fig,'peak_sort_source_ids',source_ids);
    setappdata(fig,'peak_sort_isort1',isort1);
    setappdata(fig,'peak_sort_isort2',isort2);
    setappdata(fig,'peak_sort_Sm',Sm);
    setappdata(fig,'peak_sort_order_ids',source_ids(isort1));
    setappdata(fig,'peak_sort_initialized',true);
    setappdata(fig,'peak_sort_df_changed',false);
end
function ids = sorted_original_peak_ids(fig,kept_ids)
    % Un rejet est seulement un filtre logique sur l'ordre deja calcule.
    % Une reintegration restaure sa position ; une nouvelle cellule est
    % ajoutee a la fin, sans recalculer le tri des autres cellules.
    kept_ids = kept_ids(:);
    order = getappdata(fig,'peak_sort_order_ids');
    if isempty(order)
        ids = kept_ids;
        return;
    end
    ids = order(ismember(order,kept_ids));
    ids = [ids(:);kept_ids(~ismember(kept_ids,order))];
end
function [isort1,isort2,Sm] = get_confirmed_peak_sort(fig,valid_cells,DF_final)
    % Uniquement APRES CONFIRMATION : calculer sur le DF final.
    % isort1/isort2 referencent les LIGNES de DF_final, dont l'ordre
    % correspond exactement a valid_cells (IDs originaux des cellules).
    valid_cells = valid_cells(:);
    n = numel(valid_cells);
    isort1 = []; isort2 = []; Sm = [];
    if size(DF_final,1) ~= n
        error('peak_detection_tuner:sortRowMismatch', ...
            'DF final : %d lignes pour %d cellules acceptees.', ...
            size(DF_final,1),n);
    end
    if n==0
        return;
    end
    try
        ops = getappdata(fig,'ops');
        [isort1,isort2,Sm] = ...
            raster_processing(double(DF_final),ops);
        if ~is_valid_peak_permutation(isort1,n)
            error('peak_detection_tuner:invalidSort', ...
                'raster_processing ne renvoie pas une permutation isort1 valide.');
        end
        isort1 = isort1(:);
        if ~isempty(isort2)
            if is_valid_peak_permutation(isort2,n)
                isort2 = isort2(:);
            else
                warning('peak_detection_tuner:invalidSort2', ...
                    'isort2 invalide : sortie secondaire vide.');
                isort2 = [];
            end
        end
    catch ME
        % Ne pas perdre une selection confirmee si le calcul echoue.
        % Remapper l'ordre visible sur les lignes du DF final, et vider
        % Sm/isort2 : ils peuvent ne plus correspondre aux signaux gardes.
        warning('peak_detection_tuner:confirmedSort', ...
            'Tri final indisponible (%s) ; ordre affiche conserve.',ME.message);
        ids_sorted = sorted_original_peak_ids(fig,valid_cells);
        [present,isort1] = ismember(ids_sorted,valid_cells);
        if ~all(present) || ~is_valid_peak_permutation(isort1,n)
            isort1 = (1:n)';
        else
            isort1 = isort1(:);
        end
        isort2 = [];
        Sm = [];
    end
end
function initialize_motion_energy_sort(fig,source_ids,isort_motion,viewer_mode)
    % Tri des cellules selon leur correlation Pearson signee avec la motion
    % energy. source_ids suit exactement le referentiel des lignes du DF
    % selectionne, comme pour isort1.
    source_ids = source_ids(:);
    n = numel(source_ids);
    saved_sort_valid = is_valid_peak_permutation(isort_motion,n);
    should_recompute = n > 0 && (~viewer_mode || ~saved_sort_valid);
    if should_recompute
        DF = getappdata(fig,'DF_sg');
        if isempty(DF) || max(source_ids,[],'omitnan') > size(DF,1)
            isort_motion = (1:n)';
            corr_values = nan(n,1);
        else
            [isort_motion,corr_values] = ...
                compute_motion_energy_sort(fig,double(DF(source_ids,:)));
        end
        if viewer_mode && ~saved_sort_valid
            fprintf(['Viewer : tri motion sauvegarde absent ou invalide -> ' ...
                'recalcul en memoire depuis DF et motion energy.\n']);
        end
    else
        isort_motion = isort_motion(:);
        corr_values = nan(n,1);
    end
    if n == 0
        isort_motion = zeros(0,1);
        corr_values = zeros(0,1);
    elseif ~is_valid_peak_permutation(isort_motion,n)
        isort_motion = (1:n)';
    end
    setappdata(fig,'motion_sort_source_ids',source_ids);
    setappdata(fig,'motion_sort_isort',isort_motion);
    setappdata(fig,'motion_sort_corr_values',corr_values);
    setappdata(fig,'motion_sort_order_ids',source_ids(isort_motion));
end
function ids = sorted_original_motion_ids(fig,ids)
    % Filtre l'ordre motion deja calcule sans recalculer la correlation.
    % Une cellule nouvellement reintegree mais absente du cache est ajoutee
    % en fin de liste jusqu'a la confirmation finale.
    ids = ids(:);
    order = [];
    if isappdata(fig,'motion_sort_order_ids')
        order = getappdata(fig,'motion_sort_order_ids');
    end
    if isempty(order)
        ids = ids(:);
        return;
    end
    order = order(:);
    ids = [order(ismember(order,ids)); ids(~ismember(ids,order))];
end
function isort_motion = get_confirmed_motion_sort(fig,valid_cells,DF_final)
    % Recalcule le tri motion uniquement a la confirmation, sur la meme
    % population finale que celle utilisee pour le tri raster isort1.
    valid_cells = valid_cells(:);
    n = numel(valid_cells);
    if size(DF_final,1) ~= n
        error('peak_detection_tuner:motionSortRowMismatch', ...
            'DF final : %d lignes pour %d cellules acceptees.', ...
            size(DF_final,1),n);
    end
    if n == 0
        isort_motion = zeros(0,1);
        return;
    end
    [isort_motion,~] = compute_motion_energy_sort(fig,double(DF_final));
    if ~is_valid_peak_permutation(isort_motion,n)
        warning('peak_detection_tuner:invalidMotionSort', ...
            'Tri motion invalide : ordre des cellules conserve.');
        isort_motion = (1:n)';
    end
end
function [isort_motion,corr_values] = compute_motion_energy_sort(fig,DF_rows)
    % Corrélation Pearson entre chaque trace DF/F du plan et motion_energy.
    % motion_energy est indexee en frames GLOBALES ; DF_rows est indexe en
    % frames du PLAN. On sous-echantillonne donc motion_energy exactement aux
    % frames globales correspondant a ce plan :
    % globalFrame(j) = plane + (j-1)*nPlanes.
    nCellsLocal = size(DF_rows,1);
    nFramesPlane = size(DF_rows,2);
    corr_values = nan(nCellsLocal,1);
    isort_motion = (1:nCellsLocal)';
    if nCellsLocal == 0 || nFramesPlane == 0
        return;
    end
    motion_energy = getappdata(fig,'motion_energy');
    fs_plane = getappdata(fig,'fs_plane');
    fs_motion = getappdata(fig,'fs_motion');
    plane = getappdata(fig,'plane');
    if isempty(motion_energy) || ~isvector(motion_energy) || ...
            ~isscalar(fs_plane) || ~isfinite(fs_plane) || fs_plane <= 0 || ...
            ~isscalar(fs_motion) || ~isfinite(fs_motion) || fs_motion <= 0 || ...
            ~isscalar(plane) || ~isfinite(plane)
        return;
    end
    nPlanes = max(1,round(double(fs_motion)/double(fs_plane)));
    plane = round(double(plane));
    global_frames = plane + (0:nFramesPlane-1)*nPlanes;
    motion_energy = double(motion_energy(:));
    valid_time = global_frames >= 1 & ...
        global_frames <= numel(motion_energy);
    % Exclure aussi les bad frames du plan du calcul de correlation.
    bad_segs = [];
    if isappdata(fig,'bad_segs')
        bad_segs = getappdata(fig,'bad_segs');
    end
    if ~isempty(bad_segs) && size(bad_segs,2) >= 2
        for kk = 1:size(bad_segs,1)
            a = max(1,round(double(bad_segs(kk,1))));
            b = min(nFramesPlane,round(double(bad_segs(kk,2))));
            if isfinite(a) && isfinite(b) && b >= a
                valid_time(a:b) = false;
            end
        end
    end
    plane_idx = find(valid_time);
    if numel(plane_idx) < 3
        return;
    end
    global_idx = global_frames(plane_idx);
    motion_plane = motion_energy(global_idx);
    motion_plane = motion_plane(:);
    for cid = 1:nCellsLocal
        calcium = double(DF_rows(cid,plane_idx)).';
        ok = isfinite(calcium) & isfinite(motion_plane);
        if sum(ok) < 3
            continue;
        end
        x = calcium(ok);
        y = motion_plane(ok);
        x = x - mean(x);
        y = y - mean(y);
        denom = sqrt(sum(x.^2) * sum(y.^2));
        if isfinite(denom) && denom > 0
            corr_values(cid) = sum(x.*y) / denom;
        end
    end
    % Tri decroissant selon r signe : +1 en premier, -1 en dernier.
    % Les correlations non calculables sont placees a la fin.
    sort_score = corr_values;
    sort_score(~isfinite(sort_score)) = -Inf;
    [~,isort_motion] = sortrows( ...
        [-sort_score(:) (1:nCellsLocal)'],[1 2]);
    isort_motion = isort_motion(:);
end
%% ===================== RASTER DES PICS VIEWER =====================
function refresh_peak_raster(fig,view_before)
    % view_before (facultatif) conserve le zoom durant une intervention
    % manuelle, en remappant la ligne de reference apres un changement d'IDs.
    if nargin < 2
        view_before = [];
    end
    % Affiche les pics des cellules acceptees selon l'ordre trie mis en
    % cache, en mode Viewer ou avant confirmation de detection initiale.
    % Ne modifie jamais les fichiers MAT.
    if ~ishghandle(fig)
        return;
    end
    ax = getappdata(fig,'axRaster');
    if isempty(ax) || ~isgraphics(ax,'axes')
        return;
    end
    update_raster_population_info(fig);
    raster_all = getappdata(fig,'Raster_saved');
    if isempty(raster_all) || ~ismatrix(raster_all)
        setappdata(fig,'raster_display_original_ids',[]);
        update_raster_cell_slider(fig);
        update_current_cell_raster_arrow(fig);
        cla(ax);
        text(ax,0.5,0.5,'Raster indisponible', ...
            'Units','normalized','HorizontalAlignment','center');
        update_peak_raster_title(fig);
        return;
    end
    nCells = size(raster_all,1);
    nFrames = size(raster_all,2);
    % Le raster est TOUJOURS Combined : le filtre GCaMP/Electroporated
    % s'applique seulement a la navigation et aux traces individuelles.
    % Les IDs sont ceux de F/Combined et permettent de retrouver la ligne
    % de toute cellule selectionnee, independamment de sa population.
    viewer_mode = isappdata(fig,'viewer_mode') && ...
        getappdata(fig,'viewer_mode');
    kept = logical(get_navigation_kept_mask(fig,nCells,viewer_mode));
    kept = kept(:);
    show_rejected = isappdata(fig,'show_rejected_cells') && ...
        getappdata(fig,'show_rejected_cells');
    combined_ids = (1:nCells).';
    if strcmp(getappdata(fig,'navigation_sort_mode'),'quality')
        original_ids = sort_cell_ids_for_display(fig,combined_ids);
        if ~show_rejected
            original_ids = original_ids(kept(original_ids));
        end
    else
        accepted_ids = combined_ids(kept);
        original_ids = sort_cell_ids_for_display(fig,accepted_ids);
        if show_rejected
            rejected_ids = combined_ids(~kept);
            original_ids = [original_ids(:); ...
                sort_cell_ids_for_display(fig,rejected_ids)];
        end
    end
    % N'ajouter aucune ligne en double ; garder le tri de Combined.
    original_ids = unique(original_ids(:),'stable');
    nKept = numel(original_ids);
    setappdata(fig,'raster_display_original_ids',original_ids);
    fs_plane = getappdata(fig,'fs_plane');
    fs_motion = getappdata(fig,'fs_motion');
    plane = getappdata(fig,'plane');
    plane_offset = (plane-1)/fs_motion;
    cla(ax);
    hold(ax,'on');
    if nKept>0 && nFrames>0
        opts = getappdata(fig,'opts');
        if strcmp(opts.detection_mode,'deconvolution')
            t = plane_offset + (0:nFrames-1)/fs_plane;
            active = full(logical(raster_all(original_ids,:)));
            h = imagesc(ax,t,1:nKept,uint8(active),[0 1]);
            % Laisser visibles les bandes badframes/stimulation sous les pixels actifs.
            set(h,'AlphaData',active,'HitTest','off','PickableParts','none');
            colormap(ax,[1 1 1; 0 0 0]);
        else
            [rank, frame] = find(raster_all(original_ids,:));
            if ~isempty(frame)
                t = plane_offset + (double(frame(:)')-1)/fs_plane;
                y = double(rank(:)');
                xp = reshape([t;t;nan(size(t))],[],1);
                yp = reshape([y-0.46;y+0.46;nan(size(y))],[],1);
                line(ax,xp,yp,'Color',[0 0 0],'LineWidth',1.15, ...
                    'HitTest','off','PickableParts','none');
            end
        end
        ylim(ax,[0.5 nKept+0.5]);
        ticks = unique(round(linspace(1,nKept,min(8,nKept))));
        % Afficher le RANG dans la liste visible, pas l'ID original. Sinon
        % une selection de 153 cellules dont la derniere a l'ID 258 donne
        % visuellement l'impression que le raster contient 258 lignes.
        set(ax,'YTick',ticks, ...
            'YTickLabel',cellstr(num2str(ticks(:))), ...
            'YDir','reverse', ...
            'TickLabelInterpreter','tex');
    else
        ylim(ax,[0.5 1.5]);
        set(ax,'YTick',[],'YDir','reverse');
        text(ax,0.5,0.5,'Aucune cellule retenue', ...
            'Units','normalized','HorizontalAlignment','center', ...
            'Tag','raster_empty_label');
    end
    % Echelle absolue, comprenant le decalage d'acquisition du plan.
    t_end = plane_offset + max(0,nFrames-1)/fs_plane;
    if nFrames>1
        xlim(ax,[0 t_end]);
    else
        xlim(ax,[0 max(1/fs_plane,t_end+1/fs_plane)]);
    end
    % Le raster possede sa propre echelle temporelle en secondes.
    set(ax,'XTickLabelMode','auto','XTickMode','auto');
    xlabel(ax,'Time (s)');
    ylabel(ax,'Rang cellule');
    box(ax,'on');
    hold(ax,'off');
    setappdata(fig,'raster_display_cell_count',nKept);
    update_peak_raster_title(fig);
    % Le raster est efface puis reconstruit avec cla() : recreer aussi
    % les zones badframes et stimulations, dans le meme referentiel temporel.
    refresh_raster_badframe_patch(fig);
    refresh_raster_stim_patch(fig);
    % cla() efface la ligne du raster uniquement : recreer le marqueur
    % temporel commun sur les cinq axes au meme instant, sans seek film.
    update_shared_movie_cursor(fig,getappdata(fig,'shared_movie_time'));
    % Conserver le zoom au clic Garder/Exclure. Les rangs sont compactes :
    % la cellule selectionnee (ou sa suivante si elle a ete retiree) sert
    % d'ancrage pour ajuster la fenetre verticale au nouvel ordre.
    if isstruct(view_before) && nKept > 0 && ...
            all(isfinite([view_before.xlim view_before.ylim])) && ...
            diff(view_before.xlim)>0 && diff(view_before.ylim)>0
        set(ax,'XLim',view_before.xlim);
        n_before = numel(view_before.ids);
        old_ylim = view_before.ylim;
        full_before = all(abs(old_ylim-[0.5 n_before+0.5]) < ...
            1e-6*max(1,n_before));
        if ~full_before
            span = min(diff(old_ylim),double(nKept));
            shift = 0;
            row_before = find(view_before.ids==view_before.selected_id,1);
            current_id = getappdata(fig,'cell_id');
            if ~isempty(current_id) && isscalar(current_id) && ...
                    isfinite(current_id)
                row_after = find(original_ids==current_id,1);
            else
                row_after = [];
            end
            if ~isempty(row_before) && ~isempty(row_after) && ...
                    row_before>=old_ylim(1) && row_before<=old_ylim(2)
                shift = row_after-row_before;
            end
            low = max(0.5,min(nKept+0.5-span,old_ylim(1)+shift));
            set(ax,'YLim',[low low+span]);
        end
    end
    % Une seule synchronisation finale, APRES la restauration des limites,
    % en utilisant les nouveaux IDs et la nouvelle cellule selectionnee.
    sync_raster_cell_navigation(fig);
    % Une figure complementaire ouverte doit reprendre immediatement le
    % meme tri, les memes cellules visibles et les memes limites du raster.
    refresh_tuner_metrics_figure(fig);
end
function sync_raster_navigation_after_resize(fig)
    % Le resize de la figure est asynchrone sous Windows. Attendre que les
    % positions normalisees/pixels des uipanels et axes soient finalisees,
    % puis synchroniser le curseur vertical et la fleche noire dans cet
    % ordre. Un garde evite les callbacks imbriques pendant drawnow.
    if isempty(fig) || ~ishghandle(fig)
        return;
    end
    if isappdata(fig,'raster_resize_sync_busy') && ...
            getappdata(fig,'raster_resize_sync_busy')
        return;
    end
    setappdata(fig,'raster_resize_sync_busy',true);
    cleanup = onCleanup(@() setappdata_if_valid( ...
        fig,'raster_resize_sync_busy',false)); %#ok<NASGU>
    try
        drawnow limitrate nocallbacks;
    catch
        drawnow;
    end
    update_raster_cell_slider(fig);
    update_current_cell_raster_arrow(fig);
    update_current_cell_raster_tick(fig);
    update_current_cell_raster_activity(fig);
end
function sync_raster_zoom_navigation(fig)
    % Un zoom ne doit jamais selectionner une autre cellule ou remettre les
    % limites a leur valeur initiale. Mettre seulement a jour les deux
    % controles exterieurs, sans reconstruire le raster ni ses signaux.
    if isempty(fig) || ~ishghandle(fig)
        return;
    end
    if isappdata(fig,'raster_zoom_sync_busy') && ...
            getappdata(fig,'raster_zoom_sync_busy')
        return;
    end
    setappdata(fig,'raster_zoom_sync_busy',true);
    cleanup = onCleanup(@() setappdata_if_valid( ...
        fig,'raster_zoom_sync_busy',false)); %#ok<NASGU>
    update_raster_cell_slider(fig);
    update_current_cell_raster_arrow(fig);
    sync_metrics_raster_view(fig);
end
function sync_raster_cell_navigation(fig)
    % Met a jour de facon atomique le curseur vertical ET la fleche noire
    % a partir de cell_id/raster_display_original_ids. Le drawnow force le
    % repaint des uicontrols sous Windows sans attendre une interaction.
    if isempty(fig) || ~ishghandle(fig)
        return;
    end
    update_raster_cell_slider(fig);
    update_current_cell_raster_arrow(fig);
    update_current_cell_raster_tick(fig);
    update_current_cell_raster_activity(fig);
    try
        drawnow limitrate nocallbacks;
    catch
        drawnow;
    end
end
function update_current_cell_raster_tick(fig)
    % Les graduations Y du raster restent neutres. La cellule courante
    % n'est PAS identifiee par un numero rouge : ce sont ses marques
    % d'activite qui sont surlignees en rouge (voir fonction ci-dessous).
    if isempty(fig) || ~ishghandle(fig) || ...
            ~isappdata(fig,'axRaster') || ...
            ~isappdata(fig,'raster_display_original_ids')
        return;
    end
    ax = getappdata(fig,'axRaster');
    if isempty(ax) || ~isgraphics(ax,'axes')
        return;
    end
    ids = getappdata(fig,'raster_display_original_ids');
    n = numel(ids);
    if n == 0
        set(ax,'YTick',[],'TickLabelInterpreter','none');
        return;
    end
    ticks = unique(round(linspace(1,n,min(8,n))));
    set(ax, ...
        'YTick',ticks, ...
        'YTickLabel',cellstr(num2str(ticks(:))), ...
        'TickLabelInterpreter','none');
end
function update_current_cell_raster_activity(fig)
    % Surligne en ROUGE et en trait epais les activites de la cellule
    % courante. Le surlignage est un UNIQUE objet graphique qui est
    % deplace d'une cellule a l'autre : lorsque la fleche change de ligne,
    % les pics de l'ancienne cellule redeviennent donc immediatement NOIRS
    % grace au raster noir de fond, sans accumulation d'objets rouges.
    if isempty(fig) || ~ishghandle(fig) || ...
            ~isappdata(fig,'axRaster') || ...
            ~isappdata(fig,'raster_display_original_ids') || ...
            ~isappdata(fig,'Raster_saved')
        return;
    end
    ax = getappdata(fig,'axRaster');
    if isempty(ax) || ~isgraphics(ax,'axes')
        return;
    end
    % Recuperer l'unique objet de surlignage. Apres cla(ax), le handle
    % stocke peut etre invalide : le recreer uniquement dans ce cas.
    h = [];
    if isappdata(fig,'hCurrentCellRasterActivity')
        h = getappdata(fig,'hCurrentCellRasterActivity');
    end
    if isempty(h) || ~isgraphics(h,'line') || ~isequal(ancestor(h,'axes'),ax)
        old = findobj(ax,'Tag','current_cell_raster_peaks');
        if ~isempty(old)
            delete(old);
        end
        was_held = ishold(ax);
        hold(ax,'on');
        h = line(ax,nan,nan, ...
            'Color',[0.90 0.05 0.05], ...
            'LineWidth',2.6, ...
            'HitTest','off', ...
            'PickableParts','none', ...
            'HandleVisibility','off', ...
            'Visible','off', ...
            'Tag','current_cell_raster_peaks');
        if ~was_held, hold(ax,'off'); end
        setappdata(fig,'hCurrentCellRasterActivity',h);
    end
    % Par defaut cacher/deplacer le surlignage hors du raster. Cette mise
    % a zero est importante : elle efface visuellement les anciens pics
    % rouges AVANT de calculer la nouvelle cellule.
    set(h,'XData',nan,'YData',nan,'Visible','off');
    if ~isappdata(fig,'cell_id')
        drawnow limitrate nocallbacks;
        return;
    end
    cid = getappdata(fig,'cell_id');
    ids = getappdata(fig,'raster_display_original_ids');
    raster_all = getappdata(fig,'Raster_saved');
    if isempty(cid) || ~isscalar(cid) || ~isfinite(cid) || ...
            isempty(ids) || isempty(raster_all) || ~ismatrix(raster_all)
        drawnow limitrate nocallbacks;
        return;
    end
    cid = round(cid);
    row = find(ids==cid,1);
    if isempty(row) || cid<1 || cid>size(raster_all,1)
        drawnow limitrate nocallbacks;
        return;
    end
    frames = find(raster_all(cid,:));
    if isempty(frames)
        drawnow limitrate nocallbacks;
        return;
    end
    fs_plane = getappdata(fig,'fs_plane');
    fs_motion = getappdata(fig,'fs_motion');
    plane = getappdata(fig,'plane');
    if isempty(fs_plane) || ~isfinite(fs_plane) || fs_plane<=0 || ...
            isempty(fs_motion) || ~isfinite(fs_motion) || fs_motion<=0
        drawnow limitrate nocallbacks;
        return;
    end
    plane_offset = (plane-1)/fs_motion;
    t = plane_offset + (double(frames(:)')-1)/fs_plane;
    y = repmat(double(row),size(t));
    xp = reshape([t;t;nan(size(t))],[],1);
    yp = reshape([y-0.49;y+0.49;nan(size(y))],[],1);
    % Deplacer le MEME objet rouge vers la nouvelle cellule. L'ancienne
    % position disparait et laisse voir les marques noires du raster de fond.
    set(h, ...
        'XData',xp, ...
        'YData',yp, ...
        'Color',[0.90 0.05 0.05], ...
        'LineWidth',2.6, ...
        'Visible','on');
    try
        uistack(h,'top');
    catch
    end
    % Forcer le repaint sous Windows pour que les anciens traits rouges
    % redeviennent noirs des le changement de cellule, sans clic ulterieur.
    try
        drawnow limitrate nocallbacks;
    catch
        drawnow;
    end
end
function update_current_cell_raster_arrow(fig)
    % Fleche noire a droite du raster, dans le MEME uipanel que le raster.
    % Utiliser un uicontrol local au panneau evite les problemes de z-order
    % des annotation() lorsque des uipanels recouvrent la figure.
    if ~ishghandle(fig)
        return;
    end
    old = [];
    if isappdata(fig,'hCurrentCellRasterArrow')
        old = getappdata(fig,'hCurrentCellRasterArrow');
    end
    if ~isappdata(fig,'axRaster')
        if ~isempty(old) && isgraphics(old), delete(old); end
        setappdata(fig,'hCurrentCellRasterArrow',[]);
        return;
    end
    ax = getappdata(fig,'axRaster');
    if isempty(ax) || ~isgraphics(ax,'axes')
        if ~isempty(old) && isgraphics(old), delete(old); end
        setappdata(fig,'hCurrentCellRasterArrow',[]);
        return;
    end
    if ~isappdata(fig,'cell_id') || ...
            ~isappdata(fig,'raster_display_original_ids')
        if ~isempty(old) && isgraphics(old), set(old,'Visible','off'); end
        return;
    end
    cid = getappdata(fig,'cell_id');
    ids = getappdata(fig,'raster_display_original_ids');
    if isempty(cid) || ~isscalar(cid) || ~isfinite(cid) || isempty(ids)
        if ~isempty(old) && isgraphics(old), set(old,'Visible','off'); end
        return;
    end
    row = find(ids==round(cid),1);
    if isempty(row)
        if ~isempty(old) && isgraphics(old), set(old,'Visible','off'); end
        return;
    end
    yl = get(ax,'YLim');
    if any(~isfinite(yl)) || yl(2)<=yl(1) || row<yl(1) || row>yl(2)
        if ~isempty(old) && isgraphics(old), set(old,'Visible','off'); end
        return;
    end
    panel = get(ax,'Parent');
    if isempty(panel) || ~isgraphics(panel)
        if ~isempty(old) && isgraphics(old), set(old,'Visible','off'); end
        return;
    end
    % Coordonnees pixels RELATIVES au panneau. Le centre vertical du
    % controle est place exactement au niveau de la ligne du raster.
    axPix = getpixelposition(ax,false);
    panelPix = getpixelposition(panel);
    if numel(axPix)~=4 || numel(panelPix)~=4 || ...
            panelPix(3)<=0 || panelPix(4)<=0
        if ~isempty(old) && isgraphics(old), set(old,'Visible','off'); end
        return;
    end
    fraction = (row-yl(1))/(yl(2)-yl(1));
    if strcmp(get(ax,'YDir'),'reverse')
        fraction = 1-fraction;
    end
    fraction = max(0,min(1,fraction));
    yRowPix = axPix(2) + axPix(4)*fraction;
    arrowW = max(20,round(0.020*panelPix(3)));
    arrowH = max(18,round(0.035*panelPix(4)));
    xArrowPix = axPix(1) + axPix(3) + 1;
    % Le glyphe Unicode de la fleche est rendu legerement sous le centre
    % geometrique du uicontrol sous Windows. Remonter le controle de
    % quelques pixels pour que la pointe soit visuellement alignee avec
    % le thumb du curseur vertical. Cette correction est volontairement
    % fixe en pixels car elle compense le rendu de police, pas le mapping
    % des donnees du raster.
    arrow_visual_y_offset_px = 3;
    yArrowPix = yRowPix - arrowH/2 + arrow_visual_y_offset_px;
    % Ne pas laisser la fleche passer sous le slider vertical.
    hSlider = [];
    sliderLeft = inf;
    if isappdata(fig,'hRasterCellSlider')
        hSlider = getappdata(fig,'hRasterCellSlider');
        if ~isempty(hSlider) && isgraphics(hSlider)
            sliderPix = getpixelposition(hSlider,false);
            if numel(sliderPix)==4
                sliderLeft = sliderPix(1);
            end
        end
    end
    if isfinite(sliderLeft)
        arrowW = max(12,min(arrowW,sliderLeft-xArrowPix-1));
    end
    needs_new = isempty(old) || ~isgraphics(old) || ...
        ~strcmp(get(old,'Type'),'uicontrol');
    if needs_new
        if ~isempty(old) && isgraphics(old), delete(old); end
        old = uicontrol( ...
            'Parent',panel, ...
            'Style','text', ...
            'Units','pixels', ...
            'String',char(8592), ...
            'FontSize',16, ...
            'FontWeight','bold', ...
            'ForegroundColor',[0 0 0], ...
            'BackgroundColor',get(panel,'BackgroundColor'), ...
            'HorizontalAlignment','center', ...
            'Enable','inactive', ...
            'HitTest','off', ...
            'Tag','current_cell_raster_arrow');
        setappdata(fig,'hCurrentCellRasterArrow',old);
    end
    set(old, ...
        'Parent',panel, ...
        'Units','pixels', ...
        'Position',[xArrowPix yArrowPix arrowW arrowH], ...
        'String',char(8592), ...
        'ForegroundColor',[0 0 0], ...
        'BackgroundColor',get(panel,'BackgroundColor'), ...
        'Visible','on');
    try
        uistack(old,'top');
    catch
    end
end
function queue_cell_navigation(fig,kind)
    % Les sliders uicontrol executent Callback a la fin du clic/drag.
    % Retarder le gros rafraichissement et ne garder que le dernier clic
    % d'une rafale : aucun recalcul continu pendant l'appui/deplacement.
    if isempty(fig) || ~ishghandle(fig) || ...
            ~ismember(kind,{'main','raster'})
        return;
    end
    if strcmp(kind,'main')
        h = findobj(fig,'Tag','sldr_nav_cell');
        if isempty(h), return; end
    else
        if getappdata(fig,'raster_cell_slider_syncing'), return; end
        h = getappdata(fig,'hRasterCellSlider');
    end
    if isempty(h) || ~ishghandle(h(1)), return; end
    % Seuls les curseurs de NAVIGATION CELLULAIRE remettent les meanImg.
    % Le faire meme si le curseur reste sur la meme cellule : dans ce cas,
    % update_current_cell() peut sortir avant le rafraichissement graphique.
    if getappdata(fig,'roi_movie_visible') || ...
            getappdata(fig,'full_movie_visible')
        pause_roi_movie(fig);
        pause_behavior_movie(fig);
        restore_embedded_mean_image(fig);
    end
    setappdata(fig,'cell_navigation_pending_kind',kind);
    setappdata(fig,'cell_navigation_pending_value',get(h(1),'Value'));
    stop_cell_navigation_timer(fig);
    debounce_timer = timer( ...
        'ExecutionMode','singleShot', ...
        'StartDelay',0.20, ...
        'TimerFcn',@(~,~) commit_cell_navigation(fig));
    setappdata(fig,'cell_navigation_debounce_timer',debounce_timer);
    try
        start(debounce_timer);
    catch
        stop_cell_navigation_timer(fig);
        commit_cell_navigation(fig);
    end
end
function stop_cell_navigation_timer(fig)
    if isempty(fig) || ~ishghandle(fig), return; end
    t = getappdata(fig,'cell_navigation_debounce_timer');
    setappdata(fig,'cell_navigation_debounce_timer',[]);
    if ~isempty(t) && isvalid(t)
        try, stop(t); catch, end
        try, delete(t); catch, end
    end
end
function commit_cell_navigation(fig)
    if isempty(fig) || ~ishghandle(fig), return; end
    kind = getappdata(fig,'cell_navigation_pending_kind');
    value = getappdata(fig,'cell_navigation_pending_value');
    setappdata(fig,'cell_navigation_pending_kind','');
    setappdata(fig,'cell_navigation_pending_value',[]);
    stop_cell_navigation_timer(fig);
    if isempty(value) || ~isscalar(value) || ~isfinite(value), return; end
    if strcmp(kind,'main')
        update_current_cell(fig,round(value));
    elseif strcmp(kind,'raster')
        raster_cell_slider_callback(fig,value);
    end
end
function raster_cell_slider_callback(fig,requested_value)
    % Convertir la position du curseur dans l'echelle Y ACTUELLE du raster.
    % Apres zoom, le curseur parcourt exclusivement les lignes visibles ;
    % il ne doit pas revenir a une echelle basee sur toutes les cellules.
    if isempty(fig) || ~ishghandle(fig) || ...
            ~isappdata(fig,'hRasterCellSlider') || ...
            ~isappdata(fig,'raster_display_original_ids')
        return;
    end
    if isappdata(fig,'raster_cell_slider_syncing') && ...
            getappdata(fig,'raster_cell_slider_syncing')
        return;
    end
    hSlider = getappdata(fig,'hRasterCellSlider');
    ids = getappdata(fig,'raster_display_original_ids');
    if isempty(hSlider) || ~isgraphics(hSlider) || isempty(ids)
        return;
    end
    n = numel(ids);
    ax = getappdata(fig,'axRaster');
    if isempty(ax) || ~isgraphics(ax,'axes')
        return;
    end
    yl = ylim(ax);
    first_visible = max(1,ceil(yl(1)));
    last_visible = min(n,floor(yl(2)));
    if first_visible > last_visible || ...
            ~isscalar(requested_value) || ~isfinite(requested_value)
        return;
    end
    % Sans zoom, retrouver exactement le referentiel historique du slider
    % [1,n]. Le referentiel continu [0,diff(YLim)] est reserve au zoom.
    % Ne pas melanger ces deux echelles : le pouce et la fleche divergeraient
    % meme lorsque les limites du raster sont celles d'origine.
    full_view = n > 1 && ...
        all(abs(yl-[0.5 n+0.5]) < 1e-6*max(1,n));
    if n == 1
        row = 1;
    elseif full_view
        if strcmp(get(ax,'YDir'),'reverse')
            row = n-round(requested_value)+1;
        else
            row = round(requested_value);
        end
    elseif strcmp(get(ax,'YDir'),'reverse')
        row = round(yl(2)-requested_value);
    else
        row = round(yl(1)+requested_value);
    end
    row = max(first_visible,min(last_visible,row));
    select_cell_from_raster_row(fig,row);
end
function update_raster_population_info(fig)
    % Statistiques cellulaires de la population actuellement selectionnee.
    % Le statut Selected/Excluded provient de la selection effective globale
    % puis est restreint aux IDs de la population active.
    if isempty(fig) || ~ishghandle(fig)
        return;
    end
    nCells = 0;
    if isappdata(fig,'DF_sg')
        DF = getappdata(fig,'DF_sg');
        if ~isempty(DF) && ismatrix(DF)
            nCells = size(DF,1);
        end
    end
    if nCells == 0 && isappdata(fig,'Raster_saved')
        R = getappdata(fig,'Raster_saved');
        if ~isempty(R) && ismatrix(R)
            nCells = size(R,1);
        end
    end
    initial_cells = 0;
    selected_cells = 0;
    excluded_cells = 0;
    selection_rate_pct = NaN;
    if nCells > 0
        active_ids = get_active_population_indices(fig,nCells);
        active_ids = active_ids(:);
        active_ids = active_ids(isfinite(active_ids) & ...
            active_ids>=1 & active_ids<=nCells);
        active_ids = unique(round(active_ids),'stable');
        initial_cells = numel(active_ids);
        viewer_mode = isappdata(fig,'viewer_mode') && ...
            getappdata(fig,'viewer_mode');
        kept = logical(get_navigation_kept_mask(fig,nCells,viewer_mode));
        kept = kept(:);
        if numel(kept) < nCells
            kept(end+1:nCells,1) = false;
        end
        if ~isempty(active_ids)
            selected_cells = nnz(kept(active_ids));
        end
        excluded_cells = initial_cells - selected_cells;
        if initial_cells > 0
            selection_rate_pct = 100 * selected_cells / initial_cells;
        end
    end
    bad_frames_pct = NaN;
    nFrames = 0;
    if isappdata(fig,'DF_sg')
        DF = getappdata(fig,'DF_sg');
        if ~isempty(DF) && ismatrix(DF)
            nFrames = size(DF,2);
        end
    end
    if nFrames == 0 && isappdata(fig,'Raster_saved')
        R = getappdata(fig,'Raster_saved');
        if ~isempty(R) && ismatrix(R)
            nFrames = size(R,2);
        end
    end
    if nFrames > 0
        bad_segs = [];
        if isappdata(fig,'bad_segs')
            bad_segs = getappdata(fig,'bad_segs');
        end
        try
            bad_mask = make_bad_mask_from_segments(bad_segs,nFrames);
            bad_frames_pct = 100 * nnz(bad_mask) / nFrames;
        catch
            bad_frames_pct = NaN;
        end
    end
    selected_signal = 'combined';
    if isappdata(fig,'selected_signal')
        selected_signal = lower(char(string(getappdata(fig,'selected_signal'))));
    end
    switch selected_signal
        case 'gcamp'
            population_name = 'GCaMP';
        case 'electroporated'
            population_name = 'Electroporated';
        otherwise
            population_name = 'Combined';
    end
    hPanel = findobj(fig,'Tag','panel_raster_population_info');
    if ~isempty(hPanel) && isgraphics(hPanel)
        set(hPanel,'Title',sprintf('Population info - %s',population_name));
    end
    set_raster_info_value(fig,'txt_raster_info_initial', ...
        sprintf('%d',initial_cells));
    set_raster_info_value(fig,'txt_raster_info_selected', ...
        sprintf('%d',selected_cells));
    set_raster_info_value(fig,'txt_raster_info_excluded', ...
        sprintf('%d',excluded_cells));
    if isfinite(selection_rate_pct)
        rate_text = sprintf('%.1f %%',selection_rate_pct);
    else
        rate_text = '-';
    end
    if isfinite(bad_frames_pct)
        bad_text = sprintf('%.2f %%',bad_frames_pct);
    else
        bad_text = '-';
    end
    set_raster_info_value(fig,'txt_raster_info_rate',rate_text);
    set_raster_info_value(fig,'txt_raster_info_badframes',bad_text);
end
function set_raster_info_value(fig,tag,value)
    h = findobj(fig,'Tag',tag);
    if ~isempty(h) && isgraphics(h)
        set(h,'String',value);
    end
end
function update_raster_cell_slider(fig)
    % Aligner la course du slider avec la geometrie et les YLim courantes
    % du raster. Un zoom vertical reduit l'etendue parcourue, sans changer
    % les donnees ni declencher le Callback de selection.
    if isempty(fig) || ~ishghandle(fig) || ...
            ~isappdata(fig,'hRasterCellSlider')
        return;
    end
    hSlider = getappdata(fig,'hRasterCellSlider');
    if isempty(hSlider) || ~isgraphics(hSlider)
        return;
    end
    ax = getappdata(fig,'axRaster');
    if isempty(ax) || ~isgraphics(ax,'axes')
        return;
    end
    % Retrouver la geometrie COMPACTE d'origine, y compris apres resize :
    % le depassement vertical etait 3 % de la hauteur du panneau, et non
    % la largeur du slider. L'ancien calcul ajoutait plusieurs dizaines de
    % pixels, d'ou la barre trop longue et le decalage du pouce hors zoom.
    % Le zoom ne change que la plage de valeurs, jamais la taille du slider.
    panel = get(ax,'Parent');
    axPix = getpixelposition(ax,false);
    panelPix = getpixelposition(panel);
    if numel(axPix)==4 && numel(panelPix)==4 && all(axPix(3:4)>0)
        sliderW = max(12,round(0.020*panelPix(3)));
        gap = max(4,round(0.025*panelPix(3)));
        margin = min(axPix(2),panelPix(4)-axPix(2)-axPix(4));
        endcap = max(0,min(round(0.030*panelPix(4)),floor(margin-2)));
        set(hSlider,'Units','pixels','Position',[ ...
            axPix(1)+axPix(3)+gap, axPix(2)-endcap, ...
            sliderW, axPix(4)+2*endcap]);
    end
    ids = [];
    if isappdata(fig,'raster_display_original_ids')
        ids = getappdata(fig,'raster_display_original_ids');
    end
    n = numel(ids);
    % Combined peut rester affiche meme si la sous-population ne contient
    % aucune cellule navigable. Dans ce cas, desactiver le curseur.
    order_cells = [];
    if isappdata(fig,'order_cells')
        order_cells = getappdata(fig,'order_cells');
    end
    % Le curseur vertical est inutile avec zero ou une cellule electroporee
    % navigable. Le masquer (plutot que seulement le desactiver) et le
    % restaurer des qu'une deuxieme cellule est disponible ou que la
    % population active change. Ne pas toucher au raster ni a sa fleche.
    selected_signal = getappdata(fig,'selected_signal');
    hide_slider = strcmpi(char(string(selected_signal)),'electroporated') && ...
        numel(order_cells) < 2;
    if hide_slider
        set(hSlider,'Visible','off','Enable','off');
        return;
    end
    set(hSlider,'Visible','on');
    setappdata(fig,'raster_cell_slider_syncing',true);
    cleanup = onCleanup(@() setappdata_if_valid(fig,'raster_cell_slider_syncing',false));
    yl = ylim(ax);
    first_visible = max(1,ceil(yl(1)));
    last_visible = min(n,floor(yl(2)));
    if n == 0 || isempty(order_cells) || ...
            any(~isfinite(yl)) || diff(yl)<=0 || ...
            first_visible > last_visible
        set(hSlider,'Enable','off','Min',0,'Max',1,'Value',1, ...
            'SliderStep',[1 1]);
        try, drawnow limitrate nocallbacks; catch, drawnow; end
        return;
    end
    cid = [];
    if isappdata(fig,'cell_id')
        cid = getappdata(fig,'cell_id');
    end
    row = [];
    if ~isempty(cid) && isscalar(cid) && isfinite(cid)
        row = find(ids==round(cid),1);
    end
    if isempty(row)
        row = first_visible;
    end
    % Vue integrale : reprendre l'echelle discrete d'origine (1:n).
    % Les extremites du pouce correspondent alors aux premiere/derniere
    % cellules, comme avant l'introduction du mode zoom.
    full_view = n > 1 && ...
        all(abs(yl-[0.5 n+0.5]) < 1e-6*max(1,n));
    if n == 1
        set(hSlider,'Enable','on','Min',0,'Max',1,'Value',1, ...
            'SliderStep',[1 1]);
    elseif full_view
        if strcmp(get(ax,'YDir'),'reverse')
            value = n-row+1;
        else
            value = row;
        end
        small_step = 1/(n-1);
        large_step = min(1,max(small_step,5/(n-1)));
        set(hSlider,'Enable','on','Min',1,'Max',n,'Value',value, ...
            'SliderStep',[small_step large_step]);
    else
        % Vue zoomee : conserver les YLim et mapper la position du pouce
        % sur les lignes visibles exclusivement.
        row = max(yl(1),min(yl(2),row));
        span = diff(yl);
        if strcmp(get(ax,'YDir'),'reverse')
            value = yl(2)-row;
        else
            value = row-yl(1);
        end
        value = max(0,min(span,value));
        small_step = min(1,1/span);
        large_step = min(1,5/span);
        set(hSlider,'Enable','on','Min',0,'Max',span,'Value',value, ...
            'SliderStep',[small_step large_step]);
    end
    % Forcer l'affichage du thumb a sa nouvelle position sans attendre
    % un clic utilisateur sur le controle.
    try
        drawnow limitrate nocallbacks;
    catch
        drawnow;
    end
end
function setappdata_if_valid(fig,name,value)
    if ~isempty(fig) && ishghandle(fig)
        setappdata(fig,name,value);
    end
end
function select_cell_from_raster_row(fig,row)
    % Selectionne l'ID ORIGINAL associe a la ligne du raster, puis remet
    % la barre de navigation sur son rang dans le tri actif.
    if isempty(fig) || ~ishghandle(fig) || ...
            ~isappdata(fig,'raster_display_original_ids')
        return;
    end
    ids = getappdata(fig,'raster_display_original_ids');
    if isempty(ids)
        return;
    end
    row = max(1,min(numel(ids),round(row)));
    cid = ids(row);
    order_cells = [];
    if isappdata(fig,'order_cells')
        order_cells = getappdata(fig,'order_cells');
    end
    idx = find(order_cells==cid,1);
    % Le curseur se deplace sur le raster Combined, mais la selection
    % reste restreinte aux cellules navigables du filtre en cours.
    % Une ligne GCaMP pointee en mode Electroporated est projetee sur la
    % cellule electroporee navigable la plus proche, sans changer le
    % filtre ni reconstruire un raster electropore.
    if isempty(idx)
        [found,ranks] = ismember(order_cells,ids);
        % Pendant un zoom, ne jamais projeter le curseur sur une cellule
        % invisible : cela cacherait la fleche alors que le pouce reste
        % dans la portion visible du raster.
        ax = getappdata(fig,'axRaster');
        yl = ylim(ax);
        visible_eligible = found & ranks>=yl(1) & ranks<=yl(2);
        eligible = find(visible_eligible);
        if isempty(eligible)
            sync_raster_cell_navigation(fig);
            return;
        end
        [~,nearest] = min(abs(ranks(visible_eligible)-row));
        idx = eligible(nearest);
    end
    update_current_cell(fig,idx);
    % Le deplacement du curseur vertical doit toujours entrainer
    % immediatement la fleche noire sur la ligne selectionnee.
    update_current_cell_raster_arrow(fig);
end
function refresh_raster_badframe_patch(fig)
    % Reutilise les segments en secondes deja traces sur DF, F0 et Dev.
    % N'affecte ni le Raster sauvegarde ni la selection des cellules.
    ax = getappdata(fig,'axRaster');
    if isempty(ax) || ~isgraphics(ax,'axes')
        return;
    end
    h = getappdata(fig,'hBadPatch_axRaster');
    segs = getappdata(fig,'bad_segs_time');
    if isempty(segs)
        if ~isempty(h) && isgraphics(h)
            delete(h);
        end
        setappdata(fig,'hBadPatch_axRaster',[]);
        return;
    end
    if isempty(h) || ~isgraphics(h)
        % patch() effacerait le raster si NextPlot='replace' (hold off).
        % Preserver les pics deja traces et l'etat initial de l'axe.
        was_held = ishold(ax);
        hold(ax,'on');
        h = create_badframe_patch(ax,segs);
        if ~was_held
            hold(ax,'off');
        end
        set(h,'Tag','raster_badframe_patch', ...
            'HitTest','off','PickableParts','none');
        setappdata(fig,'hBadPatch_axRaster',h);
    else
        update_badframe_patch(h,segs,ylim(ax));
    end
    % Toujours derriere les pics noirs et les points rouges courants.
    uistack(h,'bottom');
end
function update_peak_raster_title(fig)
    if ~ishghandle(fig)
        return;
    end
    ax = getappdata(fig,'axRaster');
    if isempty(ax) || ~isgraphics(ax,'axes')
        return;
    end
    plane = getappdata(fig,'plane');
    nKept = getappdata(fig,'raster_display_cell_count');
    if isempty(nKept)
        nKept = 0;
    end
    source_type = getappdata(fig,'cell_type');
    if strcmpi(source_type,'combined')
        raster_name = 'Raster Combined';
    else
        raster_name = 'Raster';
    end
    sort_mode = getappdata(fig,'navigation_sort_mode');
    switch sort_mode
        case 'quality'
            sort_label = 'qualite';
        case 'motion'
            sort_label = 'motion';
        otherwise
            sort_label = 'similarite';
    end
    caption = sprintf('%s trie des pics (%s) | plan %d | %d cellules affichees', ...
        raster_name,sort_label,plane-1,nKept);
    if getappdata(fig,'viewer_mode') && ...
            getappdata(fig,'detection_params_modified')
        caption = [caption ' | pics sauvegardes (recalcul complet a confirmer)'];
    end
    title(ax,caption,'Interpreter','none','FontSize',10);
end
function segs = stim_frames_to_time_segments(stim_frames_global, fs_motion)
    % Convert GLOBAL stimulation frames to contiguous time intervals.
    segs = zeros(0,2);
    if isempty(stim_frames_global) || ~isscalar(fs_motion) || ...
            ~isfinite(fs_motion) || fs_motion <= 0
        return;
    end
    fr = round(double(stim_frames_global(:)));
    fr = unique(fr(isfinite(fr) & fr >= 1));
    if isempty(fr)
        return;
    end
    cuts = [1; find(diff(fr) > 1) + 1; numel(fr) + 1];
    segs = zeros(numel(cuts)-1,2);
    for k = 1:numel(cuts)-1
        a = fr(cuts(k));
        b = fr(cuts(k+1)-1);
        segs(k,:) = [(a-1)/fs_motion, b/fs_motion];
    end
end
function refresh_stim_patches(fig)
    if ~ishghandle(fig), return; end
    axes_fields = { ...
        'ax1','hStimPatch_ax1'; ...
        'axF0','hStimPatch_axF0'; ...
        'axDev','hStimPatch_axDev'; ...
        'axMotion','hStimPatch_axMotion'; ...
        'axRaster','hStimPatch_axRaster'};
    for k = 1:size(axes_fields,1)
        ax = getappdata(fig,axes_fields{k,1});
        if ~isempty(ax) && isgraphics(ax,'axes')
            update_single_stim_patch(fig,axes_fields{k,2},ax);
        end
    end
end
function refresh_raster_stim_patch(fig)
    if ~ishghandle(fig), return; end
    ax = getappdata(fig,'axRaster');
    if isempty(ax) || ~isgraphics(ax,'axes'), return; end
    update_single_stim_patch(fig,'hStimPatch_axRaster',ax);
end
function update_single_stim_patch(fig, appdata_name, ax)
    if isempty(ax) || ~isgraphics(ax,'axes'), return; end
    segs = getappdata(fig,'stim_segs_time');
    h = getappdata(fig,appdata_name);
    if isempty(segs)
        if ~isempty(h) && isgraphics(h), delete(h); end
        setappdata(fig,appdata_name,[]);
        return;
    end
    if isempty(h) || ~isgraphics(h)
        was_held = ishold(ax);
        hold(ax,'on');
        h = create_stim_patch(ax,segs);
        if ~was_held, hold(ax,'off'); end
        setappdata(fig,appdata_name,h);
    else
        update_stim_patch(h,segs,ylim(ax));
    end
    if ~isempty(h) && isgraphics(h)
        % Les stimulations doivent rester derriere les traces/pics, mais
        % devant les bandes de bad frames. Cela evite qu'une stimulation
        % superposee a un artefact soit completement masquee.
        uistack(h,'bottom');
        bad_name = strrep(appdata_name,'hStimPatch_','hBadPatch_');
        if isappdata(fig,bad_name)
            hBad = getappdata(fig,bad_name);
            if ~isempty(hBad) && isgraphics(hBad)
                % En mettant ensuite le bad-frame tout en bas, le patch
                % stimulation devient le deuxieme objet le plus bas.
                uistack(hBad,'bottom');
            end
        end
    end
end
function h = create_stim_patch(ax, segs)
    if isempty(segs) || isempty(ax) || ~ishghandle(ax)
        h = gobjects(1);
        return;
    end
    [X,Y] = segs_to_patchXY(segs,ylim(ax));
    h = patch(ax,X,Y,[1 0.85 0], ...
        'FaceAlpha',0.30, ...
        'EdgeColor',[0.92 0.62 0], ...
        'LineWidth',1.25, ...
        'HitTest','off','PickableParts','none', ...
        'Tag','stim_period_patch');
    set(h,'XLimInclude','off','YLimInclude','off');
end
function update_stim_patch(h,segs,yl)
    if isempty(h) || ~isgraphics(h) || isempty(segs) || numel(yl)~=2
        return;
    end
    [X,Y] = segs_to_patchXY(segs,yl);
    set(h,'XData',X,'YData',Y);
end
function h = create_badframe_patch(ax, segs)
    if isempty(segs) || isempty(ax) || ~ishghandle(ax)
        h = gobjects(1);
        return;
    end
    yl = ylim(ax);
    [X, Y] = segs_to_patchXY(segs, yl);
    h = patch(ax, X, Y, [1 0 0], ...
        'FaceAlpha', 0.25, ...
        'EdgeColor', 'none', ...
        'HitTest', 'off');
    set(h,'XLimInclude','off','YLimInclude','off');
    uistack(h,'bottom');
end
function update_badframe_patch(h, segs, yl)
    if isempty(h) || ~isgraphics(h) || isempty(segs) || numel(yl)~=2
        return;
    end
    [X, Y] = segs_to_patchXY(segs, yl);
    set(h, 'XData', X, 'YData', Y);
end
function [X, Y] = segs_to_patchXY(segs, yl)
    y0 = yl(1); y1 = yl(2);
    n = size(segs,1);
    X = nan(1, 5*n);
    Y = nan(1, 5*n);
    for k = 1:n
        a = segs(k,1);
        b = segs(k,2);
        ii = (k-1)*5 + (1:5);
        X(ii) = [a b b a a];
        Y(ii) = [y0 y0 y1 y1 y0];
    end
end
function update_viewer_full_mean_image(fig)
    % Image moyenne COMPLETE a droite du raster. Aucun recadrage : les
    % limites couvrent toujours le plan entier. Le masque de la cellule
    % courante est indique uniquement par son contour rouge.
    if isempty(fig) || ~ishghandle(fig) || ...
            ~isappdata(fig,'axMeanFull')
        return;
    end
    ax = getappdata(fig,'axMeanFull');
    if isempty(ax) || ~isgraphics(ax,'axes')
        return;
    end
    meanImg = getappdata(fig,'meanImg');
    if isempty(meanImg) || ~ismatrix(meanImg) || ...
            ~(isnumeric(meanImg) || islogical(meanImg))
        cla(ax);
        axis(ax,'off');
        return;
    end
    meanImg = double(meanImg);
    cla(ax);
    % cla invalide l'ancien handle du film plein champ.
    setappdata(fig,'full_movie_hImg',[]);
    imagesc(ax,meanImg);
    colormap(ax,gray);
    axis(ax,'image');
    set(ax,'YDir','reverse','XTick',[],'YTick',[],'Visible','on');
    xlim(ax,[0.5 size(meanImg,2)+0.5]);
    ylim(ax,[0.5 size(meanImg,1)+0.5]);
    title(ax,'Champ complet | meanImg','FontSize',9, ...
        'Interpreter','none');
    finite_values = meanImg(isfinite(meanImg));
    if ~isempty(finite_values)
        lo = prctile(finite_values,5);
        hi = prctile(finite_values,99.5);
        if ~isfinite(lo) || ~isfinite(hi) || hi<=lo
            lo = min(finite_values);
            hi = max(finite_values);
        end
        if isfinite(lo) && isfinite(hi)
            if hi<=lo
                hi = lo + max(1,abs(lo)*1e-3);
            end
            caxis(ax,[lo hi]);
        end
    end
    cid = [];
    if isappdata(fig,'cell_id')
        cid = getappdata(fig,'cell_id');
    end
    masks = [];
    if isappdata(fig,'masks')
        masks = getappdata(fig,'masks');
    end
    mask = [];
    if ~isempty(cid) && isscalar(cid) && isfinite(cid) && ...
            ~isempty(masks) && ...
            (isnumeric(masks) || islogical(masks)) && ...
            ndims(masks)>=3 && cid>=1 && cid<=size(masks,1)
        mask = squeeze(masks(round(cid),:,:)) > 0;
    end
    % Si le pop-up est ouvert, il reste un miroir agrandi du champ complet.
    sync_full_movie_popup_from_embedded(fig);
    if isempty(mask) || ~isequal(size(mask),size(meanImg)) || ~any(mask(:))
        return;
    end
    hold(ax,'on');
    % Aucun remplissage colore sur la mean image complete : seul le contour
    % rouge de la cellule courante est affiche.
    % Contour reel en priorite ; sinon contour extrait du masque.
    has_outline = false;
    outlines_x = getappdata(fig,'outlines_x');
    outlines_y = getappdata(fig,'outlines_y');
    if iscell(outlines_x) && iscell(outlines_y) && ...
            cid<=numel(outlines_x) && cid<=numel(outlines_y)
        xx = double(outlines_x{cid}(:));
        yy = double(outlines_y{cid}(:));
        n = min(numel(xx),numel(yy));
        if n>0
            xx = xx(1:n);
            yy = yy(1:n);
            good = isfinite(xx) & isfinite(yy);
            xx = xx(good);
            yy = yy(good);
            if ~isempty(xx)
                plot(ax,xx,yy,'r-','LineWidth',1.4, ...
                    'HitTest','off','PickableParts','none');
                has_outline = true;
            end
        end
    end
    if ~has_outline
        boundaries = bwboundaries(mask,'noholes');
        for k = 1:numel(boundaries)
            b = boundaries{k};
            plot(ax,b(:,2),b(:,1),'r-','LineWidth',1.4, ...
                'HitTest','off','PickableParts','none');
        end
    end
    % Reforcer explicitement le plan entier apres les objets superposes.
    xlim(ax,[0.5 size(meanImg,2)+0.5]);
    ylim(ax,[0.5 size(meanImg,1)+0.5]);
    hold(ax,'off');
end
function show_full_field_movie_frame(fig,I,frame_index,nFrames)
    % Le champ complet n'est jamais rendu dans le tuner principal.
    % Il est affiche uniquement dans le pop-up lorsque le bouton a etat
    % "Champ complet" est sélectionné.
    if isempty(fig) || ~ishghandle(fig) || isempty(I) || ...
            ~full_movie_popup_is_open(fig) || ...
            ~getappdata(fig,'movie_full_enabled')
        return;
    end
    popup_clim = [];
    if isappdata(fig,'full_movie_popup_movie_clim')
        popup_clim = getappdata(fig,'full_movie_popup_movie_clim');
    end
    update_full_movie_popup_bad_frame_indicator(fig,frame_index);
    update_full_movie_popup_frame( ...
        fig,I, ...
        sprintf('Champ complet | frame %d / %d',frame_index,nFrames), ...
        popup_clim,true);
    sync_full_movie_popup_frame_slider(fig,frame_index,nFrames);
end
function tf = full_movie_popup_is_open(fig)
    % Tant que le pop-up Champ complet existe, il est l'unique cible du
    % rendu plein champ. Le tuner principal ne redessine donc jamais la
    % meme frame en parallele.
    tf = false;
    if isempty(fig) || ~ishghandle(fig) || ...
            ~isappdata(fig,'full_movie_popup_fig')
        return;
    end
    popup = getappdata(fig,'full_movie_popup_fig');
    tf = ~isempty(popup) && isgraphics(popup,'figure');
end

function open_full_movie_popup(fig)
    % Pop-up unique contenant uniquement les films coches dans le tuner.
    % Aucun film n'est affiche dans la figure principale.
    if isempty(fig) || ~ishghandle(fig)
        return;
    end
    [use_cell,use_full,use_behavior] = get_movie_popup_selection(fig);
    if ~(use_cell || use_full || use_behavior)
        warning('peak_detection_tuner:NoMovieSelected', ...
            'Sélectionner au moins un film disponible avant d''ouvrir le pop-up.');
        return;
    end

    % Indexer uniquement les sources effectivement demandees.
    if use_cell || use_full
        roi_data = getappdata(fig,'roi_movie_data');
        if isempty(roi_data) || ~isstruct(roi_data) || ...
                ~isfield(roi_data,'nFrames') || roi_data.nFrames < 1
            roi_data = get_roi_movie_data(fig);
        end
        if isempty(roi_data) || ~isstruct(roi_data) || ...
                ~isfield(roi_data,'nFrames') || roi_data.nFrames < 1
            use_cell = false;
            use_full = false;
            setappdata(fig,'movie_cell_enabled',false);
            setappdata(fig,'movie_full_enabled',false);
            h=findobj(fig,'Tag','cb_movie_cell'); if ~isempty(h), set(h(1),'Value',0); end
            h=findobj(fig,'Tag','cb_movie_full'); if ~isempty(h), set(h(1),'Value',0); end
        end
    end
    if use_behavior
        behavior_data = getappdata(fig,'behavior_movie_data');
        if isempty(behavior_data) || ~isstruct(behavior_data) || ...
                ~isfield(behavior_data,'nFrames') || behavior_data.nFrames < 1
            behavior_data = get_behavior_movie_data(fig);
        end
        if isempty(behavior_data) || ~isstruct(behavior_data) || ...
                ~isfield(behavior_data,'nFrames') || behavior_data.nFrames < 1
            use_behavior = false;
            setappdata(fig,'movie_behavior_enabled',false);
            h=findobj(fig,'Tag','cb_movie_behavior'); if ~isempty(h), set(h(1),'Value',0); end
        end
    end
    if ~(use_cell || use_full || use_behavior)
        update_movie_controls(fig);
        warning('peak_detection_tuner:MovieUnavailable', ...
            'Aucun des films coches ne peut etre lu.');
        return;
    end

    popup = [];
    if isappdata(fig,'full_movie_popup_fig')
        popup = getappdata(fig,'full_movie_popup_fig');
    end
    if isempty(popup) || ~isgraphics(popup,'figure')
        popup = figure( ...
            'Name','Film', ...
            'NumberTitle','off', ...
            'Color',[0.08 0.08 0.08], ...
            'MenuBar','none', ...
            'ToolBar','figure', ...
            'CloseRequestFcn',@(src,~) close_full_movie_popup(fig,src), ...
            'WindowButtonDownFcn',@(~,~) click_full_movie_popup_window(fig), ...
            'WindowButtonUpFcn',@(~,~) click_full_movie_popup_window(fig));
        set_secondary_figure_always_on_top(popup,true);

        axPopup = axes( ...
            'Parent',popup,'Units','normalized', ...
            'Position',[0.03 0.15 0.60 0.78], ...
            'Tag','ax_full_movie_popup','Visible','off');
        axis(axPopup,'image'); axis(axPopup,'off'); colormap(axPopup,gray);
        axPopupROI = axes( ...
            'Parent',popup,'Units','normalized', ...
            'Position',[0.67 0.50 0.27 0.36], ...
            'Tag','ax_full_movie_popup_roi','Visible','off');
        axis(axPopupROI,'image'); axis(axPopupROI,'off'); colormap(axPopupROI,gray);
        axPopupBehavior = axes( ...
            'Parent',popup,'Units','normalized', ...
            'Position',[0.67 0.15 0.27 0.30], ...
            'Tag','ax_full_movie_popup_behavior','Visible','off');
        axis(axPopupBehavior,'image'); axis(axPopupBehavior,'off');
        colormap(axPopupBehavior,gray);

        % Un seul cadre rouge global pendant les bad frames.
        % Avec un seul film, il epouse cet axe ; avec plusieurs films,
        % il englobe toute la zone occupee par les axes visibles.
        hBadGlobalFrame = annotation( ...
            popup,'rectangle',[0.001 0.001 0.001 0.001], ...
            'Color',[1 0.10 0.10],'LineWidth',2.4, ...
            'Visible','off','Tag','frame_popup_bad_global');

        hBack = uicontrol( ...
            'Parent',popup,'Style','pushbutton','String',char(8592), ...
            'Units','normalized','Position',[0.035 0.027 0.049 0.048], ...
            'FontWeight','bold','FontSize',13, ...
            'Tag','btn_popup_previous_active', ...
            'TooltipString','Retour au point avant lecture / episode actif precedent', ...
            'Callback',@(~,~) navigate_speed_active(fig,-1));
        hPlayPause = uicontrol( ...
            'Parent',popup,'Style','pushbutton','String',char(9654), ...
            'Units','normalized','Position',[0.092 0.027 0.061 0.048], ...
            'FontWeight','bold','FontSize',11, ...
            'Tag','btn_popup_play_pause','TooltipString','Lecture / Pause', ...
            'Callback',@(~,~) toggle_popup_play_pause(fig));
        hNext = uicontrol( ...
            'Parent',popup,'Style','pushbutton','String',char(8594), ...
            'Units','normalized','Position',[0.161 0.027 0.049 0.048], ...
            'FontWeight','bold','FontSize',13, ...
            'Tag','btn_popup_next_active', ...
            'TooltipString','Episode actif suivant', ...
            'Callback',@(~,~) navigate_speed_active(fig,+1));
        uicontrol( ...
            'Parent',popup,'Style','text','Units','normalized', ...
            'Position',[0.224 0.033 0.067 0.036], ...
            'String','Vitesse :','ForegroundColor','w', ...
            'BackgroundColor',[0.08 0.08 0.08], ...
            'Tag','lbl_popup_speed','HorizontalAlignment','right');
        speed_values = [0.25 0.50 1.00 1.50 2.00];
        speed_labels = {'0.25x','0.5x','1x','1.5x','2x'};
        speed_tags = {'btn_popup_speed_025','btn_popup_speed_050', ...
            'btn_popup_speed_100','btn_popup_speed_150','btn_popup_speed_200'};
        for ks = 1:numel(speed_values)
            uicontrol( ...
                'Parent',popup,'Style','pushbutton', ...
                'String',speed_labels{ks},'Units','normalized', ...
                'Position',[0.299+(ks-1)*0.050 0.027 0.046 0.048], ...
                'Tag',speed_tags{ks}, ...
                'TooltipString',sprintf( ...
                    'Vitesse demandee %.2fx (limite par les performances du rendu)', ...
                    speed_values(ks)), ...
                'Callback',@(~,~) set_popup_playback_speed(fig,speed_values(ks)));
        end
        % Moyennage temporel des images calciques (champ complet + cellule).
        % Aucun effet sur le film comportemental ni sur les donnees sauvegardees.
        uicontrol( ...
            'Parent',popup,'Style','text','Units','normalized', ...
            'Position',[0.562 0.033 0.098 0.036], ...
            'String','Moyennage :','ForegroundColor','w', ...
            'BackgroundColor',[0.08 0.08 0.08], ...
            'Tag','lbl_popup_average','HorizontalAlignment','right');
        average_values = [1 8 16 32];
        average_labels = {'1x','8x','16x','32x'};
        average_tags = {'btn_popup_avg_1','btn_popup_avg_8', ...
            'btn_popup_avg_16','btn_popup_avg_32'};
        for ka = 1:numel(average_values)
            uicontrol( ...
                'Parent',popup,'Style','pushbutton', ...
                'String',average_labels{ka},'Units','normalized', ...
                'Position',[0.670+(ka-1)*0.077 0.027 0.071 0.048], ...
                'Tag',average_tags{ka}, ...
                'TooltipString',sprintf( ...
                    'Moyenne glissante de %d frame(s) calciques',average_values(ka)), ...
                'Callback',@(~,~) set_popup_frame_average(fig,average_values(ka)));
        end
        % Retour discret sur les clics de selection de cellule. Si la
        % souris est captee mais aucun masque ne correspond, on l'indique
        % au lieu de ne rien faire silencieusement.
        uicontrol( ...
            'Parent',popup,'Style','text', ...
            'Units','normalized','Position',[0.035 0.146 0.370 0.021], ...
            'String','Clic sur Champ complet : selection de cellule', ...
            'ForegroundColor',[0.85 0.85 0.85], ...
            'BackgroundColor',[0.08 0.08 0.08], ...
            'HorizontalAlignment','left','FontSize',8, ...
            'Tag','lbl_popup_click_status');
        hFrame = uicontrol( ...
            'Parent',popup,'Style','slider','Units','normalized', ...
            'Position',[0.035 0.098 0.930 0.030], ...
            'Min',1,'Max',1,'Value',1,'SliderStep',[1 1], ...
            'Enable','off','Tag','sldr_popup_movie_frame', ...
            'TooltipString','Faire glisser pour parcourir les frames', ...
            'Callback',@(src,~) popup_frame_slider_changed(fig,src));
        hFrameLabel = uicontrol( ...
            'Parent',popup,'Style','text','Units','normalized', ...
            'Position',[0.405 0.141 0.190 0.026], ...
            'String','Frame 1 / 1','ForegroundColor','w', ...
            'BackgroundColor',[0.08 0.08 0.08], ...
            'FontWeight','bold','Tag','lbl_popup_movie_frame', ...
            'HorizontalAlignment','center');
        hFrameListener = [];
        try
            hFrameListener = addlistener(hFrame,'ContinuousValueChange', ...
                @(~,~) popup_frame_slider_changed(fig,hFrame));
        catch
            hFrameListener = [];
        end

        % Maintenir le placement proportionnel si le pop-up est redimensionne.
        % Le callback agit sur la geometrie, sans recharger aucune frame.
        set(popup,'SizeChangedFcn',@(~,~) configure_movie_popup_layout(fig));
        setappdata(fig,'full_movie_popup_fig',popup);
        setappdata(fig,'full_movie_popup_ax',axPopup);
        setappdata(fig,'full_movie_popup_hImg',[]);
        setappdata(fig,'full_movie_popup_cell_id',[]);
        setappdata(fig,'full_movie_popup_image_size',[]);
        setappdata(fig,'full_movie_popup_movie_clim',[]);
        setappdata(fig,'full_movie_popup_overlay_cache',[]);
        setappdata(fig,'full_movie_popup_roi_ax',axPopupROI);
        setappdata(fig,'full_movie_popup_roi_hImg',[]);
        setappdata(fig,'full_movie_popup_roi_cell_id',[]);
        setappdata(fig,'full_movie_popup_roi_image_size',[]);
        setappdata(fig,'full_movie_popup_roi_clim',[]);
        setappdata(fig,'full_movie_popup_behavior_ax',axPopupBehavior);
        setappdata(fig,'full_movie_popup_behavior_hImg',[]);
        setappdata(fig,'full_movie_popup_behavior_clim',[]);
        setappdata(fig,'full_movie_popup_previous_button',hBack);
        setappdata(fig,'full_movie_popup_play_button',hPlayPause);
        setappdata(fig,'full_movie_popup_next_button',hNext);
        setappdata(fig,'full_movie_popup_frame_slider',hFrame);
        setappdata(fig,'full_movie_popup_frame_label',hFrameLabel);
        setappdata(fig,'full_movie_popup_frame_listener',hFrameListener);
        setappdata(fig,'full_movie_popup_slider_syncing',false);
        setappdata(fig,'full_movie_popup_bad_global_frame',hBadGlobalFrame);
        setappdata(fig,'full_movie_popup_bad_active',false);
        setappdata(fig,'full_movie_popup_full_base_title','Champ complet');
        setappdata(fig,'full_movie_popup_cell_base_title','Cellule courante');

        set_popup_playback_speed(fig,getappdata(fig,'movie_playback_speed_factor'));
        set_popup_frame_average(fig,getappdata(fig,'movie_frame_average_factor'),false);
        drawnow;
        screen_size = get(groot,'ScreenSize');
        % Fenetre plus panoramique, sans maximisation obligatoire.
        popup_w = 0.76 * screen_size(3);
        popup_h = 0.78 * screen_size(4);
        popup_x = screen_size(1) + 0.5 * (screen_size(3) - popup_w);
        popup_y = screen_size(2) + 0.5 * (screen_size(4) - popup_h);
        set(popup,'Units','pixels', ...
            'OuterPosition',[popup_x popup_y popup_w popup_h]);
    else
        figure(popup);
    end

    configure_movie_popup_layout(fig);
    sync_full_movie_popup_frame_slider(fig,[],[]);
    update_movie_controls(fig);

    % Afficher immediatement le temps courant dans tous les panneaux coches.
    t = getappdata(fig,'shared_movie_time');
    if isempty(t) || ~isscalar(t) || ~isfinite(t), t = 0; end
    seek_shared_movie_time(fig,t);
end

function configure_movie_popup_layout(fig)
    % Disposition en deux zones :
    %  - Champ complet sur la gauche, visible et exploitable pour cliquer
    %    sur les cellules ;
    %  - Zoom cellule en haut a droite, comportement juste en dessous.
    % Les trois films restent independants de la barre de lecture en bas.
    % Le zoom ROI conserve une taille moderee, sans prendre toute la place.
    if isempty(fig) || ~ishghandle(fig) || ~full_movie_popup_is_open(fig)
        return;
    end
    [use_cell,use_full,use_behavior] = get_movie_popup_selection(fig);
    popup = getappdata(fig,'full_movie_popup_fig');
    hClickStatus = findobj(popup,'Tag','lbl_popup_click_status');
    if ~isempty(hClickStatus) && isgraphics(hClickStatus(1))
        set(hClickStatus(1),'Visible',on_off(use_full));
    end
    axFull = getappdata(fig,'full_movie_popup_ax');
    axCell = getappdata(fig,'full_movie_popup_roi_ax');
    axBeh  = getappdata(fig,'full_movie_popup_behavior_ax');
    axes_all = {axFull,axCell,axBeh};
    for k = 1:numel(axes_all)
        ax = axes_all{k};
        if ~isempty(ax) && isgraphics(ax,'axes')
            set(ax,'Units','normalized', ...
                'Position',[0.001 0.001 0.001 0.001]);
            axis(ax,'off');
        end
    end

    n = double(use_full)+double(use_cell)+double(use_behavior);
    if n == 0, return; end
    % Les rectangles de position indiquent l'espace DISPONIBLE. Avec
    % axis image, l'image elle-meme reste centree, sans etirement.
    switch n
        case 1
            if use_full
                set(axFull,'Position',[0.12 0.225 0.76 0.710]);
            elseif use_cell
                % Cellule seule : format confortable, mais non geant.
                set(axCell,'Position',[0.300 0.330 0.400 0.480]);
            else
                set(axBeh,'Position',[0.085 0.260 0.830 0.615]);
            end
        case 2
            if use_full && use_cell
                % Affichage aligne en hauteur, cellule centree a droite.
                set(axFull,'Position',[0.045 0.245 0.540 0.675]);
                set(axCell,'Position',[0.660 0.410 0.265 0.355]);
            elseif use_full && use_behavior
                set(axFull,'Position',[0.040 0.250 0.475 0.665]);
                set(axBeh,'Position',[0.535 0.340 0.430 0.480]);
            else
                % Zoom cellule modere, comportement bien visible a droite.
                set(axCell,'Position',[0.085 0.400 0.320 0.390]);
                set(axBeh,'Position',[0.455 0.340 0.505 0.480]);
            end
        otherwise
            % Champ complet a gauche : zone d'interaction dominante.
            % A droite : deux films centres sur la meme colonne.
            % Cellule conserve sa taille reduite demandee precedemment.
            set(axFull,'Position',[0.035 0.230 0.510 0.705]);
            set(axCell,'Position',[0.665 0.620 0.225 0.290]);
            set(axBeh, 'Position',[0.570 0.235 0.420 0.310]);
    end

    if use_full, axis(axFull,'image'); axis(axFull,'off'); end
    if use_cell, axis(axCell,'image'); axis(axCell,'off'); end
    if use_behavior, axis(axBeh,'image'); axis(axBeh,'off'); end
    update_popup_bad_frame_frames(fig);
end
function [use_cell,use_full,use_behavior] = get_movie_popup_selection(fig)
    use_cell = false; use_full = false; use_behavior = false;
    if isempty(fig) || ~ishghandle(fig), return; end
    calcium_ok = isappdata(fig,'roi_movie_available') && ...
        logical(getappdata(fig,'roi_movie_available'));
    behavior_ok = isappdata(fig,'behavior_movie_available') && ...
        logical(getappdata(fig,'behavior_movie_available'));
    use_cell = calcium_ok && logical(getappdata(fig,'movie_cell_enabled'));
    use_full = calcium_ok && logical(getappdata(fig,'movie_full_enabled'));
    use_behavior = behavior_ok && logical(getappdata(fig,'movie_behavior_enabled'));
end

function [source,nFrames,frame_idx] = get_popup_frame_source(fig)
    source = '';
    nFrames = 1;
    frame_idx = 1;
    [use_cell,use_full,use_behavior] = get_movie_popup_selection(fig);
    if use_cell || use_full
        d = getappdata(fig,'roi_movie_data');
        if isempty(d), d = get_roi_movie_data(fig); end
        if isstruct(d) && isfield(d,'nFrames') && d.nFrames>=1
            source = 'roi';
            nFrames = round(double(d.nFrames));
            frame_idx = getappdata(fig,'roi_movie_frame');
        end
    elseif use_behavior
        d = getappdata(fig,'behavior_movie_data');
        if isempty(d), d = get_behavior_movie_data(fig); end
        if isstruct(d) && isfield(d,'nFrames') && d.nFrames>=1
            source = 'behavior';
            nFrames = round(double(d.nFrames));
            frame_idx = getappdata(fig,'behavior_movie_frame');
        end
    end
    if isempty(frame_idx) || ~isscalar(frame_idx) || ~isfinite(frame_idx)
        frame_idx = 1;
    end
    frame_idx = max(1,min(nFrames,round(double(frame_idx))));
end
function toggle_popup_play_pause(fig)
    % Bouton unique du pop-up, synchronise avec le lecteur principal.
    if isempty(fig) || ~ishghandle(fig)
        return;
    end
    playing = getappdata(fig,'roi_movie_playing') || ...
        getappdata(fig,'behavior_movie_playing');
    if playing
        pause_shared_movie(fig);
    else
        play_shared_movie(fig);
    end
    update_movie_controls(fig);
end
function popup_frame_slider_changed(fig,src)
    if isempty(fig) || ~ishghandle(fig) || isempty(src) || ~isgraphics(src) || ...
            (isappdata(fig,'full_movie_popup_slider_syncing') && ...
             getappdata(fig,'full_movie_popup_slider_syncing'))
        return;
    end
    [source,nFrames,~] = get_popup_frame_source(fig);
    if isempty(source), return; end
    frame_idx = round(double(get(src,'Value')));
    frame_idx = max(1,min(nFrames,frame_idx));
    set(src,'Value',frame_idx);
    if movie_is_playing(fig), pause_shared_movie(fig); end
    prepare_manual_movie_seek(fig);
    if strcmp(source,'roi')
        fs_plane = getappdata(fig,'fs_plane');
        fs_motion = getappdata(fig,'fs_motion');
        plane = getappdata(fig,'plane');
        if ~isscalar(fs_plane) || ~isfinite(fs_plane) || fs_plane<=0 || ...
                ~isscalar(fs_motion) || ~isfinite(fs_motion) || fs_motion<=0 || ...
                ~isscalar(plane) || ~isfinite(plane)
            return;
        end
        t = (plane-1)/fs_motion + (frame_idx-1)/fs_plane;
    else
        fs_motion = getappdata(fig,'fs_motion');
        if ~isscalar(fs_motion) || ~isfinite(fs_motion) || fs_motion<=0
            return;
        end
        t = (frame_idx-1)/fs_motion;
    end
    seek_shared_movie_time(fig,t);
    sync_full_movie_popup_frame_slider(fig,frame_idx,nFrames);
end
function sync_full_movie_popup_frame_slider(fig,frame_idx,nFrames)
    if isempty(fig) || ~ishghandle(fig) || ...
            ~isappdata(fig,'full_movie_popup_frame_slider')
        return;
    end
    hFrame = getappdata(fig,'full_movie_popup_frame_slider');
    if isempty(hFrame) || ~isgraphics(hFrame), return; end
    [~,srcN,srcFrame] = get_popup_frame_source(fig);
    if nargin < 3 || isempty(nFrames) || ~isscalar(nFrames) || ...
            ~isfinite(nFrames) || round(nFrames)~=srcN
        nFrames = srcN;
        frame_idx = srcFrame;
    elseif nargin < 2 || isempty(frame_idx) || ~isscalar(frame_idx) || ...
            ~isfinite(frame_idx)
        frame_idx = srcFrame;
    end
    nFrames = max(1,round(double(nFrames)));
    frame_idx = max(1,min(nFrames,round(double(frame_idx))));
    if movie_is_playing(fig) && ...
            ~movie_aux_update_due(fig,'popup_slider_ui_clock',0.08)
        return;
    end
    setappdata(fig,'full_movie_popup_slider_syncing',true);
    cleanup = onCleanup(@() setappdata_if_valid( ...
        fig,'full_movie_popup_slider_syncing',false)); %#ok<NASGU>
    if nFrames>1
        step_small=1/(nFrames-1); step_big=min(1,100/(nFrames-1));
    else
        step_small=1; step_big=1;
    end
    set(hFrame,'Min',1,'Max',max(1,nFrames),'Value',frame_idx, ...
        'SliderStep',[step_small step_big],'Enable',on_off(nFrames>1));
    hLabel = getappdata(fig,'full_movie_popup_frame_label');
    if ~isempty(hLabel) && isgraphics(hLabel)
        set(hLabel,'String',sprintf('Frame %d / %d',frame_idx,nFrames));
    end
end
function set_popup_playback_speed(fig,speed_factor)
    % Vitesses automatiques predeterminees du pop-up. Le lecteur reste
    % adaptatif : il peut ralentir si le rendu ne suit pas, mais ne depasse
    % pas la consigne selectionnee.
    if isempty(fig) || ~ishghandle(fig)
        return;
    end
    if isempty(speed_factor) || ~isscalar(speed_factor) || ...
            ~isfinite(speed_factor)
        speed_factor = 1;
    end
    presets = [0.25 0.50 1.00 1.50 2.00];
    [~,idx] = min(abs(presets-double(speed_factor)));
    speed_factor = presets(idx);
    setappdata(fig,'movie_playback_speed_factor',speed_factor);

    tags = {'btn_popup_speed_025','btn_popup_speed_050', ...
            'btn_popup_speed_100','btn_popup_speed_150','btn_popup_speed_200'};
    for k = 1:numel(tags)
        h = findobj(fig,'Tag',tags{k});
        % Les boutons sont enfants du pop-up, pas du tuner : chercher aussi
        % explicitement dans la figure pop-up si necessaire.
        if isempty(h) && isappdata(fig,'full_movie_popup_fig')
            popup = getappdata(fig,'full_movie_popup_fig');
            if ~isempty(popup) && isgraphics(popup,'figure')
                h = findobj(popup,'Tag',tags{k});
            end
        end
        if ~isempty(h) && isgraphics(h(1))
            set(h(1),'FontWeight',on_off_font(k==idx));
        end
    end

    % Appliquer immediatement le nouveau plafond au lecteur deja actif.
    if isappdata(fig,'movie_playback_adaptive')
        state = getappdata(fig,'movie_playback_adaptive');
        if isstruct(state) && isfield(state,'source_fps') && ...
                isfield(state,'hardware_fps_max')
            % Lecture plus rapide que l'acquisition, sans saut de frames,
            % jusqu'a la limite materielle du lecteur.
            user_cap = min(state.source_fps*speed_factor, ...
                state.hardware_fps_max);
            user_cap = max(0.1,user_cap);
            state.fps_max = user_cap;
            state.target_fps = user_cap;
            state.last_frame_clock = tic;
            setappdata(fig,'movie_playback_adaptive',state);
        end
    end
end
function set_popup_frame_average(fig,average_factor,refresh_now)
    % Une seule valeur choisie pour Champ complet et Cellule : les deux
    % partagent exactement la meme frame moyenne du reg_tif.
    if isempty(fig) || ~ishghandle(fig)
        return;
    end
    if nargin<3
        refresh_now = true;
    end
    presets = [1 8 16 32];
    if isempty(average_factor) || ~isscalar(average_factor) || ...
            ~isfinite(average_factor)
        average_factor = 1;
    end
    [~,idx] = min(abs(presets-double(average_factor)));
    average_factor = presets(idx);
    previous_factor = getappdata(fig,'movie_frame_average_factor');
    setappdata(fig,'movie_frame_average_factor',average_factor);

    tags = {'btn_popup_avg_1','btn_popup_avg_8', ...
            'btn_popup_avg_16','btn_popup_avg_32'};
    popup = [];
    if isappdata(fig,'full_movie_popup_fig')
        popup = getappdata(fig,'full_movie_popup_fig');
    end
    if ~isempty(popup) && isgraphics(popup,'figure')
        for k = 1:numel(tags)
            h = findobj(popup,'Tag',tags{k});
            if ~isempty(h) && isgraphics(h(1))
                set(h(1),'FontWeight',on_off_font(k==idx));
            end
        end
    end

    if ~isequal(previous_factor,average_factor)
        % Aucune frame d'un ancien facteur ne doit contaminer la moyenne.
        setappdata(fig,'roi_movie_average_cache',[]);
        if refresh_now && full_movie_popup_is_open(fig)
            [use_cell,use_full,~] = get_movie_popup_selection(fig);
            if use_cell || use_full
                frame_index = getappdata(fig,'roi_movie_frame');
                if isempty(frame_index) || ~isscalar(frame_index) || ...
                        ~isfinite(frame_index)
                    frame_index = 1;
                end
                % Rendu immediat, meme si l'indice temporel reste identique.
                % Ne pas mettre en pause, ni faire avancer le curseur.
                show_roi_movie_frame(fig,frame_index,false);
            end
        end
    end
end

function value = on_off_font(tf)
    if tf
        value = 'bold';
    else
        value = 'normal';
    end
end
function close_full_movie_popup(fig,popup_src)
    % Fermer le pop-up et interrompre sa lecture. Le tuner principal ne
    % contient aucun film a restaurer.
    if ~isempty(fig) && ishghandle(fig)
        pause_shared_movie(fig);
    end
    popup = [];
    if nargin>=2 && ~isempty(popup_src) && isgraphics(popup_src,'figure')
        popup = popup_src;
    elseif ~isempty(fig) && ishghandle(fig) && isappdata(fig,'full_movie_popup_fig')
        popup = getappdata(fig,'full_movie_popup_fig');
    end
    if ~isempty(popup) && isgraphics(popup,'figure')
        try, delete(popup); catch, end
    end
    if ~isempty(fig) && ishghandle(fig)
        names = { ...
            'full_movie_popup_fig','full_movie_popup_ax','full_movie_popup_hImg', ...
            'full_movie_popup_cell_id','full_movie_popup_roi_ax', ...
            'full_movie_popup_roi_hImg','full_movie_popup_roi_cell_id', ...
            'full_movie_popup_roi_image_size','full_movie_popup_roi_clim', ...
            'full_movie_popup_behavior_ax','full_movie_popup_behavior_hImg', ...
            'full_movie_popup_behavior_clim','full_movie_popup_previous_button', ...
            'full_movie_popup_play_button','full_movie_popup_next_button', ...
            'full_movie_popup_frame_slider','full_movie_popup_frame_label', ...
            'full_movie_popup_movie_clim','full_movie_popup_bad_global_frame'};
        for k=1:numel(names), setappdata(fig,names{k},[]); end
        hListener = getappdata(fig,'full_movie_popup_frame_listener');
        if ~isempty(hListener), try, delete(hListener); catch, end, end
        setappdata(fig,'full_movie_popup_frame_listener',[]);
        setappdata(fig,'full_movie_popup_slider_syncing',false);
        setappdata(fig,'full_movie_popup_bad_active',false);
        % Liberer la memoire des frames mises en cache a la fermeture.
        setappdata(fig,'roi_movie_average_cache',[]);
        setappdata(fig,'full_movie_popup_overlay_cache',[]);

        % Le pop-up represente directement l'etat des boutons Film.
        % S'il est ferme, relacher les trois boutons afin qu'un seul clic
        % suffise toujours a le rouvrir.
        setappdata(fig,'movie_cell_enabled',false);
        setappdata(fig,'movie_full_enabled',false);
        setappdata(fig,'movie_behavior_enabled',false);
        h=findobj(fig,'Tag','cb_movie_cell'); if ~isempty(h), set(h(1),'Value',0); end
        h=findobj(fig,'Tag','cb_movie_full'); if ~isempty(h), set(h(1),'Value',0); end
        h=findobj(fig,'Tag','cb_movie_behavior'); if ~isempty(h), set(h(1),'Value',0); end
        update_movie_controls(fig);
    end
end
function sync_full_movie_popup_from_embedded(fig)
    % Plus d'image plein champ integree au tuner : aucune copie a effectuer.
    %#ok<INUSD>
end
function update_full_movie_popup_bad_frame_indicator(fig,frame_index)
    % Pendant une bad frame, entourer l'ensemble des films d'un cadre rouge.
    % Aucun texte BAD FRAMES n'est ajoute aux titres.
    if isempty(fig) || ~ishghandle(fig) || ...
            ~full_movie_popup_is_open(fig) || ...
            isempty(frame_index) || ~isscalar(frame_index) || ...
            ~isfinite(frame_index)
        return;
    end

    bad_active = false;
    if isappdata(fig,'bad_segs')
        bad_segs = getappdata(fig,'bad_segs');
        if isnumeric(bad_segs) && ~isempty(bad_segs)
            bad_segs = double(bad_segs);
            if isvector(bad_segs) && numel(bad_segs)==2
                bad_segs = reshape(bad_segs,1,2);
            end
            if size(bad_segs,2)>=2
                a = min(bad_segs(:,1),bad_segs(:,2));
                b = max(bad_segs(:,1),bad_segs(:,2));
                good = isfinite(a) & isfinite(b);
                f = double(frame_index);
                bad_active = any(good & f>=a & f<=b);
            end
        end
    end

    old_state = [];
    if isappdata(fig,'full_movie_popup_bad_active')
        old_state = getappdata(fig,'full_movie_popup_bad_active');
    end
    setappdata(fig,'full_movie_popup_bad_active',logical(bad_active));
    if isempty(old_state) || ~isscalar(old_state) || ...
            logical(old_state)~=logical(bad_active)
        update_popup_bad_frame_frames(fig);
    end
end

function update_popup_bad_frame_frames(fig)
    if isempty(fig) || ~ishghandle(fig) || ~full_movie_popup_is_open(fig)
        return;
    end

    if ~isappdata(fig,'full_movie_popup_bad_global_frame')
        return;
    end
    hFrame = getappdata(fig,'full_movie_popup_bad_global_frame');
    if isempty(hFrame) || ~isgraphics(hFrame)
        return;
    end

    bad_active = false;
    if isappdata(fig,'full_movie_popup_bad_active')
        value = getappdata(fig,'full_movie_popup_bad_active');
        bad_active = ~isempty(value) && isscalar(value) && logical(value);
    end
    if ~bad_active
        set(hFrame,'Visible','off');
        return;
    end

    [use_cell,use_full,use_behavior] = get_movie_popup_selection(fig);
    axes_keys = {};
    if use_full
        axes_keys{end+1} = 'full_movie_popup_ax'; %#ok<AGROW>
    end
    if use_cell
        axes_keys{end+1} = 'full_movie_popup_roi_ax'; %#ok<AGROW>
    end
    if use_behavior
        axes_keys{end+1} = 'full_movie_popup_behavior_ax'; %#ok<AGROW>
    end
    if isempty(axes_keys)
        set(hFrame,'Visible','off');
        return;
    end

    positions = zeros(0,4);
    for k = 1:numel(axes_keys)
        if ~isappdata(fig,axes_keys{k})
            continue;
        end
        ax = getappdata(fig,axes_keys{k});
        if isempty(ax) || ~isgraphics(ax,'axes')
            continue;
        end

        % Utiliser la zone REELLEMENT occupée par l'image dans l'axe.
        % Avec axis image, une image carrée placée dans un axe très large
        % laisse de grandes marges latérales : encadrer la Position de l'axe
        % produisait donc un cadre beaucoup trop large et pouvait traverser
        % le titre. Cette fonction tient compte du ratio de l'image et de la
        % taille en pixels de la figure.
        pos = popup_displayed_image_position(fig,ax);
        if numel(pos)==4 && all(isfinite(pos)) && pos(3)>0 && pos(4)>0
            positions(end+1,:) = double(pos); %#ok<AGROW>
        end
    end
    if isempty(positions)
        set(hFrame,'Visible','off');
        return;
    end

    x1 = min(positions(:,1));
    y1 = min(positions(:,2));
    x2 = max(positions(:,1)+positions(:,3));
    y2 = max(positions(:,2)+positions(:,4));

    % Le cadre doit entourer les images sans traverser les titres. On garde
    % une petite marge latérale/basse et une marge supérieure plus importante
    % pour inclure visuellement le titre de l'axe le plus haut.
    pad_side = 0.010;
    pad_bottom = 0.010;
    pad_top = 0.045;
    pos = [ ...
        x1-pad_side, ...
        y1-pad_bottom, ...
        (x2-x1)+2*pad_side, ...
        (y2-y1)+pad_bottom+pad_top];
    pos(1) = max(pos(1),0.001);
    pos(2) = max(pos(2),0.001);
    pos(3) = min(pos(3),0.998-pos(1));
    pos(4) = min(pos(4),0.998-pos(2));
    set(hFrame,'Position',pos,'Visible','on');
end

function pos = popup_displayed_image_position(fig,ax)
    % Rectangle normalisé de la zone réellement occupée par l'image dans
    % l'axe. Le résultat exclut le titre et les marges créées par axis image.
    pos = [NaN NaN NaN NaN];
    if isempty(fig) || ~ishghandle(fig) || ...
            isempty(ax) || ~isgraphics(ax,'axes')
        return;
    end

    old_ax_units = get(ax,'Units');
    set(ax,'Units','normalized');
    ax_pos = double(get(ax,'Position'));
    set(ax,'Units',old_ax_units);
    if numel(ax_pos)~=4 || any(~isfinite(ax_pos)) || ...
            ax_pos(3)<=0 || ax_pos(4)<=0
        return;
    end

    % Taille de l'image actuellement affichée dans cet axe.
    hImg = findobj(ax,'Type','image');
    if isempty(hImg)
        pos = ax_pos;
        return;
    end
    try
        C = get(hImg(1),'CData');
    catch
        C = [];
    end
    if isempty(C) || ndims(C)<2
        pos = ax_pos;
        return;
    end
    nRows = size(C,1);
    nCols = size(C,2);
    if nRows<1 || nCols<1
        pos = ax_pos;
        return;
    end

    popup = getappdata(fig,'full_movie_popup_fig');
    if isempty(popup) || ~isgraphics(popup,'figure')
        pos = ax_pos;
        return;
    end
    old_fig_units = get(popup,'Units');
    set(popup,'Units','pixels');
    fig_pos = double(get(popup,'Position'));
    set(popup,'Units',old_fig_units);
    if numel(fig_pos)~=4 || any(~isfinite(fig_pos)) || ...
            fig_pos(3)<=0 || fig_pos(4)<=0
        pos = ax_pos;
        return;
    end

    image_ratio = double(nCols) / double(nRows);
    available_w_px = ax_pos(3) * fig_pos(3);
    available_h_px = ax_pos(4) * fig_pos(4);
    if available_w_px<=0 || available_h_px<=0 || ...
            ~isfinite(image_ratio) || image_ratio<=0
        pos = ax_pos;
        return;
    end

    available_ratio = available_w_px / available_h_px;
    if available_ratio > image_ratio
        % L'image remplit la hauteur ; marges à gauche et à droite.
        image_h = ax_pos(4);
        image_w = image_ratio * image_h * fig_pos(4) / fig_pos(3);
        image_x = ax_pos(1) + 0.5*(ax_pos(3)-image_w);
        image_y = ax_pos(2);
    else
        % L'image remplit la largeur ; marges en haut et en bas.
        image_w = ax_pos(3);
        image_h = image_w * fig_pos(3) / image_ratio / fig_pos(4);
        image_x = ax_pos(1);
        image_y = ax_pos(2) + 0.5*(ax_pos(4)-image_h);
    end
    pos = [image_x image_y image_w image_h];
end

function click_full_movie_popup_window(fig)
    % L'objet sous la souris n'est PAS une condition de selection. Sur
    % certaines versions de MATLAB (et lorsque des contours sont visibles),
    % hittest(popup) ne renvoie pas l'axe plein champ et bloquait tout clic.
    % On utilise la position REELLE dans le popup, puis les coordonnees
    % de l'axe image ; aucune interaction avec le TIFF n'est necessaire.
    if isempty(fig) || ~ishghandle(fig) || ~full_movie_popup_is_open(fig) || ...
            ~getappdata(fig,'movie_full_enabled')
        return;
    end
    popup = getappdata(fig,'full_movie_popup_fig');
    ax = getappdata(fig,'full_movie_popup_ax');
    if isempty(popup) || ~isgraphics(popup,'figure') || ...
            isempty(ax) || ~isgraphics(ax,'axes')
        return;
    end
    if ~strcmp(get(popup,'SelectionType'),'normal')
        return;
    end
    % Respecter zoom/pan sans les interpreter comme un choix de cellule.
    try
        if strcmp(get(zoom(popup),'Enable'),'on') || ...
                strcmp(get(pan(popup),'Enable'),'on')
            return;
        end
    catch
    end
    % La cible doit etre PHYSIQUEMENT au-dessus de la vue plein champ.
    % Cette verification exclut les boutons, le film cellule, la camera,
    % les barres de lecture et les marges du popup. Elle ne depend pas du
    % hit-test des axes (qui pouvait retourner une annotation ou un groupe).
    if ~full_movie_pointer_inside_axes(popup,ax)
        return;
    end
    click_full_movie_cell(fig,ax);
end

function inside = full_movie_pointer_inside_axes(popup,ax)
    inside = false;
    if isempty(popup) || ~isgraphics(popup,'figure') || ...
            isempty(ax) || ~isgraphics(ax,'axes')
        return;
    end
    try
        % getpixelposition(...,true) donne la position en pixels dans la
        % figure, independamment de Units/normalization et du layout.
        box_px = double(getpixelposition(ax,true));
        point = double(get(popup,'CurrentPoint'));
        % CurrentPoint est exprime dans les Units de la figure. Convertir
        % seulement si elle n'est pas en pixels (cas des vieux viewers).
        units = get(popup,'Units');
        if ~strcmpi(units,'pixels')
            set(popup,'Units','pixels');
            point = double(get(popup,'CurrentPoint'));
            set(popup,'Units',units);
        end
        if numel(point)<2 || numel(box_px)~=4 || ...
                ~all(isfinite([point(1:2) box_px]))
            return;
        end
        inside = point(1)>=box_px(1) && ...
                 point(1)<=box_px(1)+box_px(3) && ...
                 point(2)>=box_px(2) && ...
                 point(2)<=box_px(2)+box_px(4);
    catch
        inside = false;
    end
end

function full_movie_click_status(fig,message)
    % Diagnostic visible : permet de savoir si le clic a ete capte et,
    % dans le cas negatif, si aucun masque ne correspondait au pixel.
    if isempty(fig) || ~ishghandle(fig) || ~full_movie_popup_is_open(fig)
        return;
    end
    popup = getappdata(fig,'full_movie_popup_fig');
    h = findobj(popup,'Tag','lbl_popup_click_status');
    if ~isempty(h) && isgraphics(h(1))
        set(h(1),'String',char(message));
    end
end

function click_full_movie_cell(fig,ax)
    % Navigation uniquement : aucun keep/reject ni recalcul de detection.
    if isempty(fig) || ~ishghandle(fig) || ...
            ~full_movie_popup_is_open(fig) || ...
            ~getappdata(fig,'movie_full_enabled') || ...
            isempty(ax) || ~isgraphics(ax,'axes')
        return;
    end
    popup = getappdata(fig,'full_movie_popup_fig');
    if isempty(popup) || ~isgraphics(popup,'figure') || ...
            ~strcmp(get(popup,'SelectionType'),'normal')
        return;
    end
    if isappdata(fig,'full_movie_click_busy') && ...
            getappdata(fig,'full_movie_click_busy')
        return;
    end
    hImg = getappdata(fig,'full_movie_popup_hImg');
    if isempty(hImg) || ~isgraphics(hImg,'image')
        full_movie_click_status(fig,'Image plein champ indisponible');
        return;
    end
    cp = double(get(ax,'CurrentPoint'));
    x = cp(1,1);
    y = cp(1,2);
    image_size = size(get(hImg,'CData'));
    if numel(image_size)<2 || ~all(isfinite([x y])) || ...
            x<0.5 || x>image_size(2)+0.5 || ...
            y<0.5 || y>image_size(1)+0.5
        full_movie_click_status(fig,'Clic hors de l''image');
        return;
    end

    % Desactiver les actions concurrentes pendant la navigation (les mises
    % a jour graphiques peuvent invoquer drawnow/reentrer les callbacks).
    setappdata(fig,'full_movie_click_busy',true);
    click_cleanup = onCleanup(@() setappdata_if_valid( ...
        fig,'full_movie_click_busy',false)); %#ok<NASGU>
    cid = find_full_movie_cell_at_pixel(fig,x,y,image_size(1:2));
    if isempty(cid)
        full_movie_click_status(fig, ...
            sprintf('Pixel (%d,%d) : aucune cellule',round(x),round(y)));
        return;
    end
    if isappdata(fig,'cell_id') && isequal(getappdata(fig,'cell_id'),cid)
        full_movie_click_status(fig,sprintf('Cellule %d (deja selectionnee)',cid));
        return;
    end

    % Ne pas perdre le temps courant lors de la navigation de cellules.
    t_before = getappdata(fig,'shared_movie_time');
    try
        select_combined_cell_in_tuner(fig,cid);
    catch ME
        full_movie_click_status(fig,'Erreur de selection : voir MATLAB');
        warning('peak_detection_tuner:FullMovieClickFailed', ...
            'Echec clic Champ complet (%d,%d) sur cellule %d : %s', ...
            round(x),round(y),cid,ME.message);
        return;
    end
    if ~ishghandle(fig) || ~full_movie_popup_is_open(fig)
        return;
    end
    % if ~isequal(getappdata(fig,'cell_id'),cid)
    %     full_movie_click_status(fig,'Cellule trouvee, navigation impossible');
    %     warning('peak_detection_tuner:FullMovieSelectionFailed', ...
    %         'La cellule %d a ete reconnue au pixel (%d,%d), ' ...
    %         'mais la navigation du tuner ne l''a pas selectionnee.', ...
    %         cid,round(x),round(y));
    %     return;
    % end
    full_movie_click_status(fig,sprintf('Cellule %d selectionnee',cid));
    refresh_full_movie_popup_outlines(fig);

    % refresh_data remet a jour les bornes de crop et les traces. La
    % lecture a ete arretee par la navigation ; restaurer l'image au meme
    % temps et non a la premiere frame du TIFF.
    [use_cell,use_full,~] = get_movie_popup_selection(fig);
    if use_cell || use_full
        movie_data = getappdata(fig,'roi_movie_data');
        fps = getappdata(fig,'fs_plane');
        fps_motion = getappdata(fig,'fs_motion');
        plane = getappdata(fig,'plane');
        if isstruct(movie_data) && isfield(movie_data,'nFrames') && ...
                movie_data.nFrames>0 && isscalar(t_before) && ...
                isfinite(t_before) && isscalar(fps) && ...
                isfinite(fps) && fps>0 && isscalar(fps_motion) && ...
                isfinite(fps_motion) && fps_motion>0 && ...
                isscalar(plane) && isfinite(plane)
            frame = round((t_before-(plane-1)/fps_motion)*fps)+1;
            frame = max(1,min(round(movie_data.nFrames),frame));
            show_roi_movie_frame(fig,frame,true);
        end
    end
end

function cid = find_full_movie_cell_at_pixel(fig,x,y,image_size)
    cid = [];
    if isempty(fig) || ~ishghandle(fig) || ...
            numel(image_size)<2 || any(image_size(1:2)<1)
        return;
    end
    % Pixel coordinates are identical for the TIFF and Suite2p masks:
    % masks(cell_id, row, col) = masks(cell_id, y, x).
    col = round(x);
    row = round(y);
    if col<1 || col>image_size(2) || row<1 || row>image_size(1)
        return;
    end
    masks = getappdata(fig,'masks');
    DF = getappdata(fig,'DF_sg');
    nCells = size(DF,1);
    valid_masks = (isnumeric(masks) || islogical(masks)) && ...
            ndims(masks)>=3 && ...
            size(masks,2)==image_size(1) && ...
            size(masks,3)==image_size(2) && size(masks,1)>=nCells;
    candidates = zeros(0,1);
    if valid_masks
        % Premier choix : le pixel appartient effectivement a un masque.
        % Ne pas utiliser le score / la proximite du centre de la cellule.
        covered = reshape(masks(1:nCells,row,col),[],1)>0;
        candidates = find(covered);
    end
    if isempty(candidates)
        % Secours : les versions plus anciennes peuvent contenir des
        % outlines sans matrice de masques correspondante, ou des contours
        % dont la bordure depasse d'un pixel la matrice du masque.
        % Verifier seulement l'interieur du polygone visible, jamais la
        % cellule simplement la plus proche du clic.
        ox = getappdata(fig,'outlines_x');
        oy = getappdata(fig,'outlines_y');
        if ~iscell(ox) || ~iscell(oy)
            return;
        end
        for ii=1:min([numel(ox) numel(oy) nCells])
            xx=double(ox{ii}(:));
            yy=double(oy{ii}(:));
            n=min(numel(xx),numel(yy));
            if n<3, continue; end
            xx=xx(1:n); yy=yy(1:n);
            finite=isfinite(xx) & isfinite(yy);
            if nnz(finite)<3 || x<min(xx(finite)) || ...
                    x>max(xx(finite)) || y<min(yy(finite)) || ...
                    y>max(yy(finite))
                continue;
            end
            % Les NaN separent parfois plusieurs composantes du meme ROI.
            % Les traiter separement, sans fabriquer de faux polygones.
            starts=find(diff([false;finite;false])==1);
            stops=find(diff([false;finite;false])==-1)-1;
            matched=false;
            for ib=1:numel(starts)
                ibeg=starts(ib); iend=stops(ib);
                if iend-ibeg+1>=3 && ...
                        inpolygon(x,y,xx(ibeg:iend),yy(ibeg:iend))
                    matched=true;
                    break;
                end
            end
            if matched
                candidates(end+1,1)=ii; %#ok<AGROW>
            end
        end
        if isempty(candidates), return; end
    end
    if numel(candidates)==1
        cid=double(candidates(1));
        return;
    end

    % Overlapping ROIs: prefer a cell belonging to the population the user
    % is currently browsing; if several still match, choose the smallest
    % mask (most specific cell). All options use original Combined IDs.
    active=get_active_population_indices(fig,nCells);
    within_active=ismember(candidates,active);
    if any(within_active)
        candidates=candidates(within_active);
    end
    if numel(candidates)>1 && valid_masks
        areas=zeros(numel(candidates),1);
        for k=1:numel(candidates)
            m=squeeze(masks(candidates(k),:,:));
            areas(k)=nnz(m>0);
        end
        [~,k]=min(areas);
        cid=double(candidates(k));
    else
        cid=double(candidates(1));
    end
end

function toggle_movie_population_overlays(fig,src)
    % Option d'affichage exclusivement : pas de modification des detections.
    if isempty(fig) || ~ishghandle(fig) || ...
            isempty(src) || ~isgraphics(src)
        return;
    end
    setappdata(fig,'movie_show_population_overlays', ...
        logical(get(src,'Value')));
    refresh_full_movie_popup_outlines(fig);
end

function [xx,yy] = get_full_movie_cell_outline(fig,cid,img_size)
    % Preferer les contours deja calcules par le pipeline. Si manquants,
    % reconstruire les contours depuis masks uniquement si les dimensions
    % correspondent exactement au TIFF plein champ.
    xx = [];
    yy = [];
    if isempty(cid) || ~isscalar(cid) || ~isfinite(cid) || cid<1
        return;
    end
    cid = round(double(cid));
    ox = getappdata(fig,'outlines_x');
    oy = getappdata(fig,'outlines_y');
    if iscell(ox) && iscell(oy) && ...
            cid<=min(numel(ox),numel(oy))
        x = double(ox{cid}(:));
        y = double(oy{cid}(:));
        n = min(numel(x),numel(y));
        x = x(1:n);
        y = y(1:n);
        good = isfinite(x) & isfinite(y);
        if nnz(good)>=3
            xx = x(good);
            yy = y(good);
            return;
        end
    end
    masks = getappdata(fig,'masks');
    if ~(isnumeric(masks) || islogical(masks)) || ...
            ndims(masks)<3 || cid>size(masks,1) || ...
            ~isequal([size(masks,2) size(masks,3)],img_size(1:2))
        return;
    end
    mask = squeeze(masks(cid,:,:))>0;
    if ~any(mask(:))
        return;
    end
    boundaries = bwboundaries(mask,'noholes');
    x_parts = cell(numel(boundaries),1);
    y_parts = cell(numel(boundaries),1);
    for ib=1:numel(boundaries)
        b=boundaries{ib};
        x_parts{ib}=[double(b(:,2));NaN];
        y_parts{ib}=[double(b(:,1));NaN];
    end
    if ~isempty(boundaries)
        xx=vertcat(x_parts{:});
        yy=vertcat(y_parts{:});
    end
end

function overlay_cache = get_full_movie_population_outline_cache(fig,img_size)
    % Precalcul unique des points des contours des deux sous-populations.
    % Les NaN separant les cellules permettent un seul objet line par type,
    % meme pour des milliers de ROIs : rendu leger pendant le playback.
    overlay_cache = getappdata(fig,'full_movie_popup_overlay_cache');
    DF = getappdata(fig,'DF_sg');
    nCells = size(DF,1);
    if isstruct(overlay_cache) && isfield(overlay_cache,'img_size') && ...
            isequal(overlay_cache.img_size,img_size(1:2)) && ...
            isequal(overlay_cache.nCells,nCells)
        return;
    end
    ep_ids = getappdata(fig,'electroporated_indices');
    ep_ids = normalize_electroporated_indices(ep_ids,nCells);
    is_ep = false(nCells,1);
    is_ep(ep_ids) = true;
    xs_g = cell(nCells,1); ys_g = cell(nCells,1);
    xs_e = cell(nCells,1); ys_e = cell(nCells,1);
    for ic=1:nCells
        [x,y] = get_full_movie_cell_outline(fig,ic,img_size);
        if isempty(x)
            continue;
        end
        % Chaque ROI est disjointe de la precedente dans le meme trace.
        x = [x(:);NaN];
        y = [y(:);NaN];
        if is_ep(ic)
            xs_e{ic}=x; ys_e{ic}=y;
        else
            xs_g{ic}=x; ys_g{ic}=y;
        end
    end
    overlay_cache = struct( ...
        'img_size',img_size(1:2), 'nCells',nCells, ...
        'x_gcamp',vertcat(xs_g{:}), 'y_gcamp',vertcat(ys_g{:}), ...
        'x_ep',vertcat(xs_e{:}), 'y_ep',vertcat(ys_e{:}));
    setappdata(fig,'full_movie_popup_overlay_cache',overlay_cache);
end

function refresh_full_movie_popup_outlines(fig)
    % Ne touche ni aux pixels TIFF, ni au temps, ni aux figures d'analyse.
    % La cellule courante est TOUJOURS surlignee (1.8 pt), meme lorsque
    % Show overlays est decoche. Les autres contours ne sont visibles que
    % si la checkbox est active et dans la population affichee.
    if isempty(fig) || ~ishghandle(fig) || ...
            ~full_movie_popup_is_open(fig) || ...
            ~getappdata(fig,'movie_full_enabled')
        return;
    end
    ax = getappdata(fig,'full_movie_popup_ax');
    hImg = getappdata(fig,'full_movie_popup_hImg');
    img_size = getappdata(fig,'full_movie_popup_image_size');
    if isempty(ax) || ~isgraphics(ax,'axes') || ...
            isempty(hImg) || ~isgraphics(hImg,'image') || ...
            isempty(img_size) || numel(img_size)<2
        return;
    end

    % Ne supprimer que nos contours, jamais l'image, le titre ou les axes.
    old = findobj(ax,'Tag','full_movie_cell_type_outline');
    if ~isempty(old), delete(old); end
    old = findobj(ax,'Tag','full_movie_population_outline');
    if ~isempty(old), delete(old); end

    green = [0.10 0.90 0.25];
    blue  = [0.10 0.50 1.00];
    was_hold = ishold(ax);
    hold(ax,'on');
    if isappdata(fig,'movie_show_population_overlays') && ...
            getappdata(fig,'movie_show_population_overlays')
        overlay_cache = get_full_movie_population_outline_cache(fig,img_size);
        mode = lower(char(string(getappdata(fig,'selected_signal'))));
        if (strcmp(mode,'combined') || strcmp(mode,'gcamp')) && ...
                ~isempty(overlay_cache.x_gcamp)
            plot(ax,overlay_cache.x_gcamp,overlay_cache.y_gcamp,'-', ...
                'Color',green,'LineWidth',0.85, ...
                'HitTest','off','PickableParts','none', ...
                'Tag','full_movie_population_outline');
        end
        if (strcmp(mode,'combined') || strcmp(mode,'electroporated')) && ...
                ~isempty(overlay_cache.x_ep)
            plot(ax,overlay_cache.x_ep,overlay_cache.y_ep,'-', ...
                'Color',blue,'LineWidth',0.85, ...
                'HitTest','off','PickableParts','none', ...
                'Tag','full_movie_population_outline');
        end
    end
    cid = getappdata(fig,'cell_id');
    if ~isempty(cid) && isscalar(cid) && isfinite(cid)
        ep_ids = getappdata(fig,'electroporated_indices');
        if isnumeric(ep_ids) && any(ep_ids(:)==cid)
            color = blue;
        else
            color = green;
        end
        [x,y] = get_full_movie_cell_outline(fig,cid,img_size);
        if ~isempty(x)
            plot(ax,x,y,'-','Color',color,'LineWidth',1.8, ...
                'HitTest','off','PickableParts','none', ...
                'Tag','full_movie_cell_type_outline');
        end
    end
    if ~was_hold, hold(ax,'off'); end
end

function update_full_movie_popup_frame(fig,I,title_text,popup_clim,defer_draw)
    if nargin < 5 || isempty(defer_draw)
        defer_draw = false;
    end
    if isempty(fig) || ~ishghandle(fig) || isempty(I) || ...
            ~isappdata(fig,'full_movie_popup_fig') || ...
            ~isappdata(fig,'full_movie_popup_ax')
        return;
    end
    popup = getappdata(fig,'full_movie_popup_fig');
    ax = getappdata(fig,'full_movie_popup_ax');
    if isempty(popup) || ~isgraphics(popup,'figure') || ...
            isempty(ax) || ~isgraphics(ax,'axes')
        return;
    end

    cid = [];
    if isappdata(fig,'cell_id')
        cid = getappdata(fig,'cell_id');
    end
    popup_cid = [];
    if isappdata(fig,'full_movie_popup_cell_id')
        popup_cid = getappdata(fig,'full_movie_popup_cell_id');
    end
    hImg = [];
    if isappdata(fig,'full_movie_popup_hImg')
        hImg = getappdata(fig,'full_movie_popup_hImg');
    end

    recreate = isempty(hImg) || ~isgraphics(hImg,'image');
    popup_image_size = [];
    if isappdata(fig,'full_movie_popup_image_size')
        popup_image_size = getappdata(fig,'full_movie_popup_image_size');
    end
    if ~recreate
        recreate = ~isequal(popup_image_size,size(I));
    end

    if recreate
        cla(ax);
        hImg = imagesc(ax,I);
        % IMPORTANT : capturer directement les clics sur l'image.
        % Le WindowButtonDownFcn seul pouvait ne rien recevoir selon la
        % cible de hit-testing et le rendu de MATLAB/Windows.
        % Les lignes des contours ont HitTest=off / PickableParts=none.
        set(hImg,'HitTest','on','PickableParts','all', ...
            'ButtonDownFcn',@(~,~) click_full_movie_popup_window(fig));
        set(ax,'HitTest','on','PickableParts','all', ...
            'ButtonDownFcn',@(~,~) click_full_movie_popup_window(fig));
        setappdata(fig,'full_movie_popup_hImg',hImg);
        setappdata(fig,'full_movie_popup_cell_id',cid);
        setappdata(fig,'full_movie_popup_image_size',size(I));
        colormap(ax,gray);
        axis(ax,'image');
        axis(ax,'off');
        set(ax,'YDir','reverse');
        xlim(ax,[0.5 size(I,2)+0.5]);
        ylim(ax,[0.5 size(I,1)+0.5]);

        % Les overlays sont des objets graphiques statiques, independants
        % des frames TIFF et du moyennage temporel.
        refresh_full_movie_popup_outlines(fig);
    else
        % Compatibilite avec une image deja instanciee (par exemple apres
        % changement de population ou de facteur de moyennage).
        set(hImg,'CData',I, ...
            'HitTest','on','PickableParts','all', ...
            'ButtonDownFcn',@(~,~) click_full_movie_popup_window(fig));
        setappdata(fig,'full_movie_popup_cell_id',cid);
    end

    valid_popup_clim = nargin >= 4 && isnumeric(popup_clim) && ...
        numel(popup_clim)==2 && all(isfinite(popup_clim)) && ...
        popup_clim(2)>popup_clim(1);
    if valid_popup_clim
        clim(ax,double(popup_clim(:).'));
    else
        % Premiere frame du film : definir une echelle robuste directement
        % sur les intensites TIFF. Ceci evite le CLim MATLAB par defaut
        % [0 1], qui saturerait une image uint16 en blanc.
        v = double(I(isfinite(I)));
        if ~isempty(v)
            lo = prctile(v,1);
            hi = prctile(v,99.5);
            if ~isfinite(lo) || ~isfinite(hi) || hi<=lo
                lo = min(v);
                hi = max(v);
            end
            if isfinite(lo) && isfinite(hi)
                if hi<=lo
                    hi = lo + max(1,abs(lo)*1e-3);
                end
                popup_clim = [lo hi];
                clim(ax,popup_clim);
                % Sauver uniquement l'echelle du FILM. Une meanImg copiee
                % dans le popup peut avoir une autre dynamique d'intensite.
                if contains(char(string(title_text)),'frame','IgnoreCase',true)
                    setappdata(fig,'full_movie_popup_movie_clim',popup_clim);
                end
            end
        end
    end
    if nargin < 3 || isempty(title_text)
        title_text = 'Champ complet';
    end
    setappdata(fig,'full_movie_popup_full_base_title',char(string(title_text)));
    if ~movie_is_playing(fig) || ...
            movie_aux_update_due(fig,'popup_title_ui_clock',0.08)
        title(ax,title_text,'Interpreter','none', ...
            'Color','w','FontSize',12,'FontWeight','bold');
    end
    if recreate
        update_popup_bad_frame_frames(fig);
    end
    % Pendant la lecture popup, le drawnow est differe jusqu'a ce que le
    % crop cellule ait recu LA MEME frame, afin de rendre les deux panneaux
    % ensemble sans doubler les rafraichissements graphiques.
    if ~defer_draw
        drawnow nocallbacks;
    end
end

function update_full_movie_popup_roi_frame( ...
        fig,cropImg,frame_index,nFrames,xmin,ymin)
    % Film zoome de la cellule courante dans le popup Champ complet.
    % cropImg provient de la frame TIFF deja lue : aucune lecture disque
    % supplementaire n'est effectuee.
    if isempty(fig) || ~ishghandle(fig) || isempty(cropImg) || ...
            ~full_movie_popup_is_open(fig) || ...
            ~isappdata(fig,'full_movie_popup_roi_ax')
        return;
    end
    ax = getappdata(fig,'full_movie_popup_roi_ax');
    if isempty(ax) || ~isgraphics(ax,'axes')
        return;
    end
    cid = getappdata(fig,'cell_id');
    old_cid = getappdata(fig,'full_movie_popup_roi_cell_id');
    hImg = getappdata(fig,'full_movie_popup_roi_hImg');
    old_size = getappdata(fig,'full_movie_popup_roi_image_size');
    recreate = isempty(hImg) || ~isgraphics(hImg,'image') || ...
        ~isequal(old_cid,cid) || ~isequal(old_size,size(cropImg));
    if recreate
        cla(ax);
        hImg = imagesc(ax,cropImg);
        setappdata(fig,'full_movie_popup_roi_hImg',hImg);
        setappdata(fig,'full_movie_popup_roi_cell_id',cid);
        setappdata(fig,'full_movie_popup_roi_image_size',size(cropImg));
        colormap(ax,gray);
        axis(ax,'image');
        axis(ax,'off');
        set(ax,'YDir','reverse');
        xlim(ax,[0.5 size(cropImg,2)+0.5]);
        ylim(ax,[0.5 size(cropImg,1)+0.5]);
        v = double(cropImg(isfinite(cropImg)));
        if ~isempty(v)
            lo = prctile(v,1);
            hi = prctile(v,99.5);
            if ~isfinite(lo) || ~isfinite(hi) || hi<=lo
                lo = min(v);
                hi = max(v);
            end
            if isfinite(lo) && isfinite(hi)
                if hi<=lo
                    hi = lo + max(1,abs(lo)*1e-3);
                end
                clim(ax,[lo hi]);
                setappdata(fig,'full_movie_popup_roi_clim',[lo hi]);
            end
        end
        % Contour de la cellule dans les coordonnees du crop.
        if ~isempty(cid) && isscalar(cid) && isfinite(cid)
            ox = getappdata(fig,'outlines_x');
            oy = getappdata(fig,'outlines_y');
            if iscell(ox) && iscell(oy) && cid>=1 && ...
                    cid<=min(numel(ox),numel(oy))
                xx = double(ox{cid}(:));
                yy = double(oy{cid}(:));
                n = min(numel(xx),numel(yy));
                if n>0
                    xx = xx(1:n)-xmin+1;
                    yy = yy(1:n)-ymin+1;
                    good = isfinite(xx) & isfinite(yy);
                    if any(good)
                        hold(ax,'on');
                        plot(ax,xx(good),yy(good),'r-', ...
                            'LineWidth',1.5,'HitTest','off', ...
                            'PickableParts','none');
                        hold(ax,'off');
                    end
                end
            end
        end
        pixel_size_um = getappdata(fig,'pixel_size_um');
        add_scale_bar(ax,pixel_size_um);
        % Titre statique : ne jamais reecrire le numero de frame pendant
        % la lecture du popup. Les bad frames sont indiquees par un cadre rouge.
        if ~isempty(cid) && isscalar(cid) && isfinite(cid)
            cell_title = sprintf('Cellule %d',round(cid));
        else
            cell_title = 'Cellule courante';
        end
        setappdata(fig,'full_movie_popup_cell_base_title',cell_title);
        title(ax,cell_title, ...
            'Interpreter','none','Color','w','FontSize',11, ...
            'FontWeight','bold');
    else
        set(hImg,'CData',cropImg);
        popup_roi_clim = getappdata(fig,'full_movie_popup_roi_clim');
        if isnumeric(popup_roi_clim) && numel(popup_roi_clim)==2 && ...
                all(isfinite(popup_roi_clim)) && popup_roi_clim(2)>popup_roi_clim(1)
            clim(ax,double(popup_roi_clim(:).'));
        end
    end
    if recreate
        update_popup_bad_frame_frames(fig);
    end
    %#ok<NASGU> frame_index nFrames are intentionally not shown in the title.
end

function update_viewer_roi_zoom(fig)
    % Image moyenne recadree sur la cellule active dans le Viewer.
    % Image moyenne dans le Viewer : elle utilise le meme axe que le
    % film ROI, mais sans modifier les timers ni les indices de frames.
    if ~ishghandle(fig) || ~isappdata(fig,'axViewerROI')
        return;
    end
    ax = getappdata(fig,'axViewerROI');
    if isempty(ax) || ~isgraphics(ax,'axes')
        return;
    end
    % La navigation peut avoir ete temporairement vide : restaurer l'axe.
    set(ax,'Visible','on');
    meanImg = getappdata(fig,'meanImg');
    if isempty(meanImg) || ~ismatrix(meanImg) || ...
            ~(isnumeric(meanImg) || islogical(meanImg))
        cla(ax);
        title(ax,'ROI indisponible');
        return;
    end
    cid = getappdata(fig,'cell_id');
    masks = getappdata(fig,'masks');
    mask = [];
    if ~isempty(cid) && isscalar(cid) && isfinite(cid) && ...
            ~isempty(masks) && ...
            (isnumeric(masks) || islogical(masks)) && ...
            ndims(masks)>=3 && cid>=1 && cid<=size(masks,1)
        mask = squeeze(masks(round(cid),:,:)) > 0;
    end
    if isempty(mask) || ~isequal(size(mask),size(meanImg)) || ...
            ~any(mask(:))
        cla(ax);
        imagesc(ax,double(meanImg));
        colormap(ax,gray);
        axis(ax,'image');
        set(ax,'YDir','reverse','XTick',[],'YTick',[]);
        title(ax,'ROI | masque indisponible');
        return;
    end
    [y,x] = find(mask);
    pad = 12;
    xmin = max(1,min(x)-pad);
    xmax = min(size(meanImg,2),max(x)+pad);
    ymin = max(1,min(y)-pad);
    ymax = min(size(meanImg,1),max(y)+pad);
    % Toujours actualiser le crop de la cellule courante ; la video
    % emploie exactement ces bornes lors de la prochaine lecture.
    setappdata(fig,'roi_crop_bounds',[xmin xmax ymin ymax]);
    crop = double(meanImg(ymin:ymax,xmin:xmax));
    cla(ax);
    imagesc(ax,crop);
    colormap(ax,gray);
    axis(ax,'image');
    set(ax,'YDir','reverse','XTick',[],'YTick',[]);
    finite_values = crop(isfinite(crop));
    if ~isempty(finite_values)
        lo = prctile(finite_values,5);
        hi = prctile(finite_values,99.5);
        if ~isfinite(lo) || ~isfinite(hi) || hi<=lo
            lo = min(finite_values);
            hi = max(finite_values);
        end
        if isfinite(lo) && isfinite(hi)
            if hi<=lo
                hi = lo+max(1,abs(lo)*1e-3);
            end
            caxis(ax,[lo hi]);
        end
    end
    hold(ax,'on');
    % Tracer les vrais outlines en priorite (coordonnees MATLAB 1-based).
    % S'ils sont absents, extraire le contour du masque de la ROI.
    has_outline = false;
    outlines_x = getappdata(fig,'outlines_x');
    outlines_y = getappdata(fig,'outlines_y');
    if iscell(outlines_x) && iscell(outlines_y) && ...
            cid<=numel(outlines_x) && cid<=numel(outlines_y)
        xx = double(outlines_x{cid}(:));
        yy = double(outlines_y{cid}(:));
        n = min(numel(xx),numel(yy));
        if n>0
            xx = xx(1:n);
            yy = yy(1:n);
            good = isfinite(xx) & isfinite(yy);
            xx = xx(good);
            yy = yy(good);
            if ~isempty(xx)
                plot(ax,xx-xmin+1,yy-ymin+1,'r-','LineWidth',1.5);
                has_outline = true;
            end
        end
    end
    if ~has_outline
        mask_crop = mask(ymin:ymax,xmin:xmax);
        boundaries = bwboundaries(mask_crop,'noholes');
        for k = 1:numel(boundaries)
            b = boundaries{k};
            plot(ax,b(:,2),b(:,1),'r-','LineWidth',1.5);
        end
    end
    pixel_size_um = getappdata(fig,'pixel_size_um');
    add_scale_bar(ax,pixel_size_um);
    % Cette fonction correspond a l'etat mean image (navigation cellule
    % ou deplacement manuel du curseur). Une pause manuelle du film ne
    % passe plus par cette fonction et conserve donc la frame courante.
    update_viewer_roi_title(fig);
    hold(ax,'off');
    refresh_movie_popup_current_time(fig);
end
function update_viewer_roi_title(fig)
    % L'axe du tuner affiche uniquement la mean image de la cellule.
    % Son titre reste donc statique et ne suit jamais les frames du pop-up.
    if isempty(fig) || ~ishghandle(fig) || ~isappdata(fig,'axViewerROI')
        return;
    end
    ax = getappdata(fig,'axViewerROI');
    if isempty(ax) || ~isgraphics(ax,'axes') || ~isappdata(fig,'cell_id')
        return;
    end
    cid = getappdata(fig,'cell_id');
    if isempty(cid) || ~isscalar(cid) || ~isfinite(cid), return; end
    title(ax,sprintf('Cellule %d',round(cid)),'Interpreter','none');
end
function update_roi_zoom(fig)
    if ~isappdata(fig,'axROI')
        return;
    end
    ax = ...
        getappdata( ...
            fig, ...
            'axROI');
    if isempty(ax) || ...
            ~ishghandle(ax)
        return;
    end
    % Le crop est recalcule pour chaque cellule.
    setappdata(fig,'roi_crop_bounds',[]);
    %==============================================================
    % IMAGE MOYENNE
    %==============================================================
    meanImg = [];
    if isappdata(fig,'meanImg')
        meanImg = ...
            getappdata( ...
                fig, ...
                'meanImg');
    end
    if isempty(meanImg) || ...
            ~(isnumeric(meanImg) || islogical(meanImg))
        cla(ax);
        title( ...
            ax, ...
            'ROI indisponible');
        return;
    end
    meanImg = ...
        double(meanImg);
    %==============================================================
    % CELLULE COURANTE
    %==============================================================
    if ~isappdata(fig,'cell_id')
        cla(ax);
        imagesc( ...
            ax, ...
            meanImg);
        colormap(ax,gray);
        axis(ax,'image');
        set( ...
            ax, ...
            'YDir', ...
            'reverse');
        title( ...
            ax, ...
            'ROI indisponible');
        return;
    end
    cid = ...
        round( ...
            getappdata( ...
                fig, ...
                'cell_id'));
    %==============================================================
    % PIXEL SIZE
    %==============================================================
    pixel_size_um = NaN;
    if isappdata(fig,'pixel_size_um')
        pixel_size_um = ...
            getappdata( ...
                fig, ...
                'pixel_size_um');
    end
    %==============================================================
    % MASQUE
    %
    % Utilisé uniquement pour définir automatiquement le crop.
    % Il n'est plus utilisé pour l'overlay.
    %==============================================================
    mask = [];
    if isappdata(fig,'masks')
        masks = ...
            getappdata( ...
                fig, ...
                'masks');
        if ~isempty(masks) && ...
                (isnumeric(masks) || islogical(masks)) && ...
                ndims(masks) >= 3 && ...
                cid >= 1 && ...
                cid <= size(masks,1)
            mask = ...
                squeeze( ...
                    masks(cid,:,:));
        end
    end
    %==============================================================
    % VRAIS OUTLINES
    %==============================================================
    outline_x = [];
    outline_y = [];
    if isappdata(fig,'outlines_x') && ...
            isappdata(fig,'outlines_y')
        outlines_x = ...
            getappdata( ...
                fig, ...
                'outlines_x');
        outlines_y = ...
            getappdata( ...
                fig, ...
                'outlines_y');
        if iscell(outlines_x) && ...
                iscell(outlines_y) && ...
                cid >= 1 && ...
                cid <= numel(outlines_x) && ...
                cid <= numel(outlines_y)
            outline_x = ...
                outlines_x{cid};
            outline_y = ...
                outlines_y{cid};
        end
    end
    %==============================================================
    % SI MASQUE INDISPONIBLE
    %==============================================================
    if isempty(mask)
        cla(ax);
        imagesc( ...
            ax, ...
            meanImg);
        colormap(ax,gray);
        axis(ax,'image');
        set( ...
            ax, ...
            'YDir', ...
            'reverse');
        title( ...
            ax, ...
            sprintf( ...
                'Cellule %d (masque indisponible)', ...
                cid));
        add_scale_bar( ...
            ax, ...
            pixel_size_um);
        return;
    end
    mask = ...
        logical(mask);
    if ~ismatrix(mask) || ...
            ~any(mask(:))
        cla(ax);
        imagesc( ...
            ax, ...
            meanImg);
        colormap(ax,gray);
        axis(ax,'image');
        set( ...
            ax, ...
            'YDir', ...
            'reverse');
        title( ...
            ax, ...
            sprintf( ...
                'Cellule %d (masque vide)', ...
                cid));
        add_scale_bar( ...
            ax, ...
            pixel_size_um);
        return;
    end
    %==============================================================
    % VÉRIFICATION DIMENSIONS
    %==============================================================
    [Himg,Wimg] = ...
        size(meanImg);
    [Hm,Wm] = ...
        size(mask);
    if Himg ~= Hm || ...
            Wimg ~= Wm
        cla(ax);
        imagesc( ...
            ax, ...
            meanImg);
        colormap(ax,gray);
        axis(ax,'image');
        set( ...
            ax, ...
            'YDir', ...
            'reverse');
        title( ...
            ax, ...
            sprintf( ...
                'Cellule %d (taille masque/image incompatible)', ...
                cid));
        add_scale_bar( ...
            ax, ...
            pixel_size_um);
        return;
    end
    %==============================================================
    % BOUNDING BOX AUTO
    %==============================================================
    [y,x] = ...
        find(mask);
    pad = 12;
    xmin = ...
        max( ...
            1, ...
            floor(min(x)) - pad);
    xmax = ...
        min( ...
            size(meanImg,2), ...
            ceil(max(x)) + pad);
    ymin = ...
        max( ...
            1, ...
            floor(min(y)) - pad);
    ymax = ...
        min( ...
            size(meanImg,1), ...
            ceil(max(y)) + pad);
    %==============================================================
    % CROP UTILISE AUSSI PAR LE FILM
    %==============================================================
    setappdata( ...
        fig, ...
        'roi_crop_bounds', ...
        [xmin xmax ymin ymax]);
    cropImg = ...
        meanImg( ...
            ymin:ymax, ...
            xmin:xmax);
    %==============================================================
    % CONTRASTE AUTO
    %==============================================================
    v = ...
        cropImg( ...
            isfinite(cropImg));
    if isempty(v)
        lo = ...
            min( ...
                cropImg(:));
        hi = ...
            max( ...
                cropImg(:));
    else
        lo = ...
            prctile( ...
                v, ...
                5);
        hi = ...
            prctile( ...
                v, ...
                99.5);
        if ~isfinite(lo) || ...
                ~isfinite(hi) || ...
                hi <= lo
            lo = ...
                min(v);
            hi = ...
                max(v);
        end
    end
    %==============================================================
    % AFFICHAGE IMAGE
    %==============================================================
    cla(ax);
    imagesc( ...
        ax, ...
        cropImg);
    colormap(ax,gray);
    axis(ax,'image');
    set( ...
        ax, ...
        'YDir', ...
        'reverse');
    clim( ...
        ax, ...
        [lo hi]);
    hold(ax,'on');
    %==============================================================
    % VRAI OUTLINE
    %
    % On considère ici que outlines_x / outlines_y sont déjà
    % exprimés en coordonnées MATLAB 1-based.
    %==============================================================
    if ~isempty(outline_x) && ...
            ~isempty(outline_y)
        outline_x = ...
            double( ...
                outline_x(:));
        outline_y = ...
            double( ...
                outline_y(:));
        n = ...
            min( ...
                numel(outline_x), ...
                numel(outline_y));
        outline_x = ...
            outline_x(1:n);
        outline_y = ...
            outline_y(1:n);
        good = ...
            isfinite(outline_x) & ...
            isfinite(outline_y);
        outline_x = ...
            outline_x(good);
        outline_y = ...
            outline_y(good);
        if ~isempty(outline_x)
            %------------------------------------------------------
            % Coordonnées image globale -> coordonnées du crop
            %------------------------------------------------------
            outline_x_crop = ...
                outline_x - xmin + 1;
            outline_y_crop = ...
                outline_y - ymin + 1;
            plot( ...
                ax, ...
                outline_x_crop, ...
                outline_y_crop, ...
                'r-', ...
                'LineWidth', ...
                1.5);
        end
    end
    %==============================================================
    % SCALE BAR
    %==============================================================
    add_scale_bar( ...
        ax, ...
        pixel_size_um);
    %==============================================================
    % TITRE
    %==============================================================
    iscell_label = '';
    if isappdata(fig,'iscell_idx_display')
        iscell_idx_display = ...
            getappdata( ...
                fig, ...
                'iscell_idx_display');
        if ~isempty(iscell_idx_display) && ...
                cid >= 1 && ...
                cid <= numel(iscell_idx_display) && ...
                isfinite(iscell_idx_display(cid))
            iscell_label = ...
                sprintf( ...
                    ' | iscell idx %d', ...
                    round( ...
                        iscell_idx_display(cid) - 1));
        end
    end
    title( ...
        ax, ...
        sprintf( ...
            'Cellule %d%s', ...
            cid, ...
            iscell_label), ...
        'Interpreter', ...
        'none');
    hold(ax,'off');
    refresh_movie_popup_current_time(fig);
end
function refresh_movie_popup_current_time(fig)
    % Apres un changement de cellule, mettre a jour le crop du pop-up au
    % temps courant sans relancer automatiquement la lecture.
    if isempty(fig) || ~ishghandle(fig) || ~full_movie_popup_is_open(fig)
        return;
    end
    t=getappdata(fig,'shared_movie_time');
    if isempty(t) || ~isscalar(t) || ~isfinite(t), t=0; end
    seek_shared_movie_time(fig,t);
end
function add_scale_bar(ax, pixel_size_um)
    if isempty(ax) || ~ishghandle(ax) || ~isfinite(pixel_size_um) || pixel_size_um <= 0
        return;
    end
    xl = xlim(ax);
    yl = ylim(ax);
    w = abs(diff(xl));
    h = abs(diff(yl));
    if w <= 0 || h <= 0
        return;
    end
    candidate_um = [5 10 20 25 50 100];
    target_um = 0.25 * w * pixel_size_um;
    [~, idx] = min(abs(candidate_um - target_um));
    bar_um = candidate_um(idx);
    bar_px = bar_um / pixel_size_um;
    x0 = xl(1) + 0.08 * w;
    x1 = x0 + bar_px;
    y0 = yl(1) + 0.92 * h;

    % Ne jamais laisser plot() remplacer l'image deja presente dans l'axe.
    % Dans le popup cellule, cela effacait le crop et recadrait l'axe autour
    % de la seule barre d'echelle. Preserver l'etat hold de l'appelant.
    was_hold = ishold(ax);
    hold(ax,'on');
    plot(ax, [x0 x1], [y0 y0], 'k-', 'LineWidth', 5, 'Clipping', 'off', ...
        'HitTest','off','PickableParts','none');
    plot(ax, [x0 x1], [y0 y0], 'w-', 'LineWidth', 3, 'Clipping', 'off', ...
        'HitTest','off','PickableParts','none');
    text(ax, (x0+x1)/2, y0 - 0.04*h, sprintf('%g \\mum', bar_um), ...
        'Color','w', 'FontWeight','bold', 'HorizontalAlignment','center', ...
        'VerticalAlignment','bottom', 'Clipping','off', ...
        'BackgroundColor','k', 'Margin',1, ...
        'HitTest','off','PickableParts','none');
    % Les overlays ne doivent jamais modifier le cadrage de l'image.
    xlim(ax,xl);
    ylim(ax,yl);
    if ~was_hold
        hold(ax,'off');
    end
end
%% ===================== GUI PARAMETERS =====================
function make_slider(parent,fig,label,field,minv,maxv,val,pos)
    intFields = {'savgol_win_ms','savgol_poly','window_size_s','refrac_ms'};
    if ismember(field,intFields)
        val = round(max(minv, min(maxv, val)));
        fmt = '%s = %d';
    else
        val = max(minv, min(maxv, val));
        fmt = '%s = %.2f';
    end
    uicontrol('Parent',parent,'Style','text', ...
        'String',sprintf(fmt,label,val), ...
        'Units','normalized', ...
        'Position',[pos(1) pos(2)+pos(4)+0.002 pos(3) 0.020], ...
        'Tag',['lbl_' field], ...
        'HorizontalAlignment','left', ...
        'FontWeight','normal');
    uicontrol('Parent',parent,'Style','slider', ...
        'Min',minv, ...
        'Max',maxv, ...
        'Value',val, ...
        'Units','normalized', ...
        'Position',pos, ...
        'Tag',['sldr_' field], ...
        'Callback',@(src,~) update_param(fig,field,get(src,'Value')));
end
function toggle_detection_parameters(fig)
    if isempty(fig) || ~ishghandle(fig)
        return;
    end
    visible = false;
    if isappdata(fig,'detection_parameters_visible')
        visible = logical(getappdata(fig,'detection_parameters_visible'));
    end
    set_detection_parameters_visibility(fig,~visible);
end
function set_detection_parameters_visibility(fig,visible)
    if isempty(fig) || ~ishghandle(fig)
        return;
    end
    fields = {'window_size_s','prominence_factor','refrac_ms','savgol_win_ms'};
    state = on_off(logical(visible));
    for k = 1:numel(fields)
        hSlider = findobj(fig,'Tag',['sldr_' fields{k}]);
        hLabel = findobj(fig,'Tag',['lbl_' fields{k}]);
        if ~isempty(hSlider) && all(ishghandle(hSlider))
            set(hSlider,'Visible',state);
        end
        if ~isempty(hLabel) && all(ishghandle(hLabel))
            set(hLabel,'Visible',state);
        end
    end
    hReset = findobj(fig,'Tag','btn_reset_detection_params');
    if ~isempty(hReset) && all(ishghandle(hReset))
        set(hReset,'Visible',state);
        if visible
            try
                uistack(hReset,'top');
            catch
            end
        end
    end
    hToggle = findobj(fig,'Tag','btn_toggle_detection_parameters');
    if ~isempty(hToggle) && all(ishghandle(hToggle))
        if visible
            set(hToggle,'String','Hide detection parameters');
        else
            set(hToggle,'String','Show detection parameters');
        end
    end
    setappdata(fig,'detection_parameters_visible',logical(visible));
end
function reset_detection_params(fig)
    if isempty(fig) || ...
            ~ishghandle(fig) || ...
            ~isappdata(fig,'opts')
        return;
    end
    %==============================================================
    % VALEURS PAR DEFAUT
    %==============================================================
    default_values = ...
        struct( ...
            'window_size_s',       120, ...
            'prominence_factor',     1, ...
            'refrac_ms',           300, ...
            'savgol_win_ms',       300);
    fields = ...
        fieldnames(default_values);
    opts = ...
        getappdata( ...
            fig, ...
            'opts');
    changed_fields = ...
        {};
    %==============================================================
    % REPLACER LES SLIDERS ET IDENTIFIER LES VRAIS CHANGEMENTS
    %==============================================================
    for k = 1:numel(fields)
        field = ...
            fields{k};
        default_value = ...
            default_values.(field);
        hSlider = ...
            findobj( ...
                fig, ...
                'Tag', ...
                ['sldr_' field]);
        if ~isempty(hSlider) && ...
                isgraphics(hSlider)
            set( ...
                hSlider, ...
                'Value', ...
                default_value);
        end
        current_value = ...
            NaN;
        if isfield(opts,field) && ...
                ~isempty(opts.(field))
            current_value = ...
                double(opts.(field));
        end
        if ~isfinite(current_value) || ...
                abs(current_value - default_value) > eps(max(1,abs(default_value)))
            changed_fields{end+1} = ...
                field; %#ok<AGROW>
        end
    end
    %==============================================================
    % RIEN A CHANGER
    %==============================================================
    if isempty(changed_fields)
        return;
    end
    %==============================================================
    % APPLIQUER LES VALEURS PAR DEFAUT
    %
    % update_param garde exactement la meme logique que lorsqu'un
    % curseur est deplace manuellement :
    %   - mise a jour opts
    %   - recalcul interactif de la cellule courante
    %   - en Viewer : comparaison avec les parametres initiaux
    %   - bouton Confirmer debloque seulement si changement effectif
    %==============================================================
    for k = 1:numel(changed_fields)
        field = ...
            changed_fields{k};
        update_param( ...
            fig, ...
            field, ...
            default_values.(field));
    end
end
function update_param(fig, field, value)
    viewer_mode = ...
        isappdata(fig,'viewer_mode') && ...
        getappdata(fig,'viewer_mode');
    opts = ...
        getappdata(fig,'opts');
    fs_plane = ...
        getappdata(fig,'fs_plane');
    intFields = { ...
        'savgol_win_ms', ...
        'savgol_poly', ...
        'window_size_s', ...
        'refrac_ms'};
    if ismember(field,intFields)
        value = ...
            round(value);
        value = ...
            max(0,value);
    else
        value = ...
            max(0,value);
    end
    %==============================================================
    % METTRE A JOUR LES OPTIONS
    %==============================================================
    opts.(field) = ...
        value;
    opts = ...
        convert_opts_ms_to_frames( ...
            opts, ...
            fs_plane);
    setappdata( ...
        fig, ...
        'opts', ...
        opts);
    % Seuls ces parametres changent le DF utilise par raster_processing.
    % La suppression / reintegration d'une cellule ne pose PAS ce flag.
    if ismember(field,{'window_size_s','savgol_win_ms','savgol_poly'})
        setappdata(fig,'peak_sort_df_changed',true);
    end
    %==============================================================
    % LABEL DU SLIDER
    %==============================================================
    lbl = ...
        findobj( ...
            fig, ...
            'Tag', ...
            ['lbl_' field]);
    if ~isempty(lbl)
        eqPos = ...
            strfind( ...
                lbl.String, ...
                '=');
        if ~isempty(eqPos)
            base = ...
                strtrim( ...
                    lbl.String(1:eqPos(1)-1));
        else
            base = ...
                field;
        end
        if strcmp(field,'savgol_win_ms')
            lbl.String = ...
                sprintf( ...
                    '%s = %d ms (%d frames)', ...
                    base, ...
                    value, ...
                    opts.savgol_win);
        elseif ismember(field,intFields)
            lbl.String = ...
                sprintf( ...
                    '%s = %d', ...
                    base, ...
                    value);
        else
            lbl.String = ...
                sprintf( ...
                    '%s = %.2f', ...
                    base, ...
                    value);
        end
    end
    %==============================================================
    % VIEWER : comparer avec les valeurs initiales, sans marquer la
    % selection cellulaire comme modifiee par un simple curseur.
    %
    % - débloque Confirmer sélection
    % - aucune sauvegarde tant que l'utilisateur ne confirme pas
    % - à la confirmation : recalcul complet du plan
    %==============================================================
    if viewer_mode
        update_population_action_buttons(fig);
    end
    %==============================================================
    % CELLULE COURANTE
    %==============================================================
    if ~isappdata(fig,'cell_id')
        return;
    end
    cid = ...
        getappdata( ...
            fig, ...
            'cell_id');
    if isempty(cid) || ...
            ~isscalar(cid) || ...
            ~isfinite(cid)
        return;
    end
    cid = ...
        round(cid);
    DF_sg = ...
        getappdata( ...
            fig, ...
            'DF_sg');
    if cid < 1 || ...
            cid > size(DF_sg,1)
        return;
    end
    if isappdata(fig,'bad_segs')
        bad_segs = ...
            getappdata( ...
                fig, ...
                'bad_segs');
    else
        bad_segs = [];
    end
    %==============================================================
    % WINDOW / SAVGOL
    %
    % Recalcul immédiat uniquement de la cellule courante pour
    % l'affichage interactif.
    % Le plan entier sera recalculé seulement à la confirmation.
    %==============================================================
    if ismember( ...
            field, ...
            {'window_size_s','savgol_win_ms','savgol_poly'})
        F = get_tuner_raw_fluorescence(fig);
        if isempty(F) || ...
                cid > size(F,1)
            return;
        end
        F_cell = ...
            F(cid,:);
        [ ...
            DF_raw_cell, ...
            F0_cell ...
        ] = ...
            F_processing( ...
                F_cell, ...
                bad_segs, ...
                fs_plane, ...
                opts.window_size);
        DF_sg_cell = ...
            savgol_transform( ...
                DF_raw_cell, ...
                opts);
        noise_cell = ...
            estimate_noise( ...
                DF_raw_cell);
        DF_raw = ...
            getappdata( ...
                fig, ...
                'DF_raw');
        DF_sg = ...
            getappdata( ...
                fig, ...
                'DF_sg');
        F0 = ...
            getappdata( ...
                fig, ...
                'F0');
        noise_est = ...
            getappdata( ...
                fig, ...
                'noise_est');
        if isempty(DF_raw) || ...
                size(DF_raw,1) ~= size(F,1)
            DF_raw = ...
                nan(size(F));
        end
        if isempty(DF_sg) || ...
                size(DF_sg,1) ~= size(F,1)
            DF_sg = ...
                nan(size(F));
        end
        if isempty(F0) || ...
                size(F0,1) ~= size(F,1)
            F0 = ...
                nan(size(F));
        end
        if isempty(noise_est) || ...
                numel(noise_est) ~= size(F,1)
            noise_est = ...
                nan(size(F,1),1);
        else
            noise_est = ...
                noise_est(:);
        end
        DF_raw(cid,:) = ...
            DF_raw_cell;
        DF_sg(cid,:) = ...
            DF_sg_cell;
        F0(cid,:) = ...
            F0_cell;
        noise_est(cid,1) = ...
            noise_cell;
        setappdata(fig,'DF_raw',DF_raw);
        setappdata(fig,'DF_sg',DF_sg);
        setappdata(fig,'F0',F0);
        setappdata(fig,'noise_est',noise_est);
    end
    %==============================================================
    % TOUS LES PARAMETRES
    %
    % Recalcul immédiat des pics de la cellule courante.
    %==============================================================
    setappdata(fig,'autotervals',[]);
    setappdata(fig,'auto_peaks',[]);
    if isappdata(fig,'seuil_detection_last')
        rmappdata(fig,'seuil_detection_last');
    end
    auto_detect_and_add(fig);
    %==============================================================
    % Nombre de pics de la cellule courante
    %==============================================================
    if isappdata(fig,'auto_peaks') && ...
            isappdata(fig,'n_peaks_all')
        auto_peaks = ...
            getappdata( ...
                fig, ...
                'auto_peaks');
        n_peaks_all = ...
            getappdata( ...
                fig, ...
                'n_peaks_all');
        if cid >= 1 && ...
                cid <= numel(n_peaks_all)
            n_peaks_all(cid) = ...
                numel(auto_peaks);
            setappdata( ...
                fig, ...
                'n_peaks_all', ...
                n_peaks_all);
        end
    end
    refresh_data(fig);
    update_peak_raster_title(fig);
    drawnow;
end
function recompute_viewer_detection_all( ...
        fig, ...
        preprocessing_changed)
    if isempty(fig) || ...
            ~ishghandle(fig)
        return;
    end
    if nargin < 2 || ...
            isempty(preprocessing_changed)
        preprocessing_changed = ...
            false;
    end
    preprocessing_changed = ...
        logical(preprocessing_changed(1));
    %==============================================================
    % INPUTS
    %==============================================================
    opts = ...
        getappdata( ...
            fig, ...
            'opts');
    fs_plane = ...
        getappdata( ...
            fig, ...
            'fs_plane');
    if isappdata(fig,'bad_segs')
        bad_segs = ...
            getappdata( ...
                fig, ...
                'bad_segs');
    else
        bad_segs = [];
    end
    %==============================================================
    % PREPROCESSING
    %
    % F_raw n'est lu QUE si un parametre de preprocessing a change.
    % Sinon, DF_sg / DF_raw / F0 / noise_est sauvegardes restent la
    % source de verite et seuls qualite + pics sont recalcules.
    %==============================================================
    if preprocessing_changed
        F = get_tuner_raw_fluorescence(fig);
        if isempty(F)
            error( ...
                'peak_detection_tuner:MissingFullFForPreprocessing', ...
                ['Viewer : F complet indisponible alors qu''un parametre ' ...
                 'de preprocessing a ete modifie.']);
        end
        [ ...
            DF_raw_all, ...
            F0_all ...
        ] = ...
            F_processing( ...
                F, ...
                bad_segs, ...
                fs_plane, ...
                opts.window_size);
        if strcmp(opts.detection_mode,'deconvolution')
            opts = run_tuner_cascade(DF_raw_all,fs_plane,bad_segs,opts);
            setappdata(fig,'opts',opts);
            DF_sg_all = DF_raw_all;
        else
            DF_sg_all = savgol_transform(DF_raw_all,opts);
        end
        noise_est_all = ...
            estimate_noise( ...
                DF_raw_all);
    else
        DF_raw_all = ...
            getappdata( ...
                fig, ...
                'DF_raw');
        DF_sg_all = ...
            getappdata( ...
                fig, ...
                'DF_sg');
        F0_all = ...
            getappdata( ...
                fig, ...
                'F0');
        noise_est_all = ...
            getappdata( ...
                fig, ...
                'noise_est');
        if isempty(DF_sg_all)
            error( ...
                'peak_detection_tuner:MissingViewerDFForRecompute', ...
                ['Viewer : DF_sg sauvegarde indisponible pour le ' ...
                 'recalcul des pics.']);
        end
    end
    %==============================================================
    % QUALITY
    %==============================================================
    [ ...
        ~, ...
        SNR, ...
        score, ...
        cells_sorted_by_quality, ...
        ~, ...
        ~, ...
        ~ ...
    ] = ...
        compute_snr_quality( ...
            DF_sg_all, ...
            noise_est_all, ...
            opts, ...
            bad_segs);
    score_quality_percentile = ...
        nan(size(score));
    valid_score = ...
        isfinite(score);
    [~,order_score] = ...
        sort( ...
            score(valid_score), ...
            'ascend');
    tmp = ...
        nan( ...
            sum(valid_score), ...
            1);
    if ~isempty(tmp)
        tmp(order_score) = ...
            linspace( ...
                0, ...
                100, ...
                sum(valid_score));
    end
    score_quality_percentile(valid_score) = ...
        tmp;
    %==============================================================
    % PEAKS COMPLETS
    %==============================================================
    nCells = ...
        size(DF_sg_all,1);
    nFrames = ...
        size(DF_sg_all,2);
    Raster_all = ...
        false( ...
            nCells, ...
            nFrames);
    Acttmp2_all = ...
        cell(nCells,1);
    thresholds_all = ...
        nan(nCells,1);
    n_peaks_all = ...
        zeros(nCells,1);
    for cid = 1:nCells
        x = ...
            DF_sg_all(cid,:).';
        sigma = ...
            noise_est_all(cid);
        if ~isfinite(sigma) || ...
                sigma <= 0
            sigma = ...
                std( ...
                    x, ...
                    'omitnan');
        end
        if ~isfinite(sigma) || ...
                sigma <= 0
            sigma = eps;
        end
        out = ...
            detect_peaks_cell_core( ...
                x, ...
                sigma, ...
                opts, ...
                bad_segs, cid);
        Acttmp2_all{cid} = ...
            out.locs_raw;
        thresholds_all(cid) = ...
            out.threshold;
        n_peaks_all(cid) = ...
            numel(out.locs_raw);
        if ~isempty(out.locs_raw)
            Raster_all( ...
                cid, ...
                out.locs_raw) = ...
                true;
        end
    end
    %==============================================================
    % APPDATA
    %==============================================================
    setappdata(fig,'DF_raw',DF_raw_all);
    setappdata(fig,'DF_sg',DF_sg_all);
    setappdata(fig,'F0',F0_all);
    setappdata(fig,'noise_est',noise_est_all);
    setappdata(fig,'SNR',SNR);
    setappdata(fig,'score_quality',score);
    setappdata(fig,'cells_sorted_by_quality',cells_sorted_by_quality);
    setappdata(fig,'score_quality_percentile',score_quality_percentile);
    setappdata(fig,'Raster_saved',Raster_all);
    setappdata(fig,'Acttmp2_saved',Acttmp2_all);
    setappdata(fig,'thresholds_saved',thresholds_all);
    setappdata(fig,'n_peaks_all',n_peaks_all);
end
%% ===================== FILMS INTEGRES AU VIEWER =====================
function restore_embedded_mean_image(fig)
    % Le tuner ne contient plus de films : restaurer signifie seulement
    % redessiner la mean image de la cellule courante.
    if isempty(fig) || ~ishghandle(fig), return; end
    setappdata(fig,'roi_movie_hImg',[]);
    if getappdata(fig,'viewer_mode')
        update_viewer_roi_zoom(fig);
    else
        update_roi_zoom(fig);
    end
end
%% ===================== COMMANDE VIDEO UNIQUE =====================
function navigate_speed_active(fig,direction)
    % Naviguer entre les DEBUTS des episodes binaires speed_active.
    % Tous les temps sont globaux, comme la camera et motion_energy.
    % Aucune action sur les donnees de detection ou sur la selection.
    if isempty(fig) || ~ishghandle(fig) || ...
            ~ismember(direction,[-1 1])
        return;
    end
    % Premier Retour apres une lecture lancee depuis un clic/drag : revenir
    % UNE SEULE FOIS a la position exacte avant Play. Au prochain appui,
    % executer la recherche habituelle du debut de periode active.
    if direction < 0
        return_time = getappdata(fig,'movie_preplay_return_time');
        if ~isempty(return_time) && isscalar(return_time) && ...
                isfinite(return_time)
            setappdata(fig,'movie_preplay_return_time',[]);
            setappdata(fig,'manual_movie_seek_pending',false);
            pause_roi_movie(fig);
            pause_behavior_movie(fig);
            setappdata(fig,'speed_active_stop_time',[]);
            setappdata(fig,'speed_active_last_onset_time',[]);
            seek_shared_movie_time(fig,return_time);
            return;
        end
    end
    % Une vraie navigation par episode abandonne l'ancien point de retour.
    setappdata(fig,'movie_preplay_return_time',[]);
    setappdata(fig,'manual_movie_seek_pending',false);
    onset_times = getappdata(fig,'speed_active_onset_times');
    end_times = getappdata(fig,'speed_active_end_times');
    if isempty(onset_times) || numel(onset_times) ~= numel(end_times)
        return;
    end
    % Arreter le seul timer actif avant le saut.
    pause_roi_movie(fig);
    pause_behavior_movie(fig);
    setappdata(fig,'speed_active_stop_time',[]);
    % Determiner les bornes communes REELLES des films disponibles.
    % Cette operation indexe les TIFF au plus une fois (cache existant).
    current_time = getappdata(fig,'shared_movie_time');
    if isempty(current_time) || ~isscalar(current_time) || ...
            ~isfinite(current_time)
        current_time = 0;
    end
    seek_shared_movie_time(fig,current_time);
    current_time = getappdata(fig,'shared_movie_time');
    max_time = getappdata(fig,'shared_movie_max_time');
    min_time = 0;
    roi_data = getappdata(fig,'roi_movie_data');
    crop = getappdata(fig,'roi_crop_bounds');
    if (getappdata(fig,'movie_cell_enabled') || ...
            getappdata(fig,'movie_full_enabled')) && ...
            getappdata(fig,'roi_movie_available') && ...
            ~isempty(roi_data) && ...
            (numel(crop)==4 || getappdata(fig,'movie_full_enabled'))
        min_time = (getappdata(fig,'plane')-1) / ...
            getappdata(fig,'fs_motion');
    end
    if isempty(max_time) || ~isscalar(max_time) || isnan(max_time)
        max_time = Inf;
    end
    % Exclure les debuts hors de l'intervalle commun : sinon, seek()
    % les ramenerait a une borne sans parvenir a l'episode demande.
    fs_motion = getappdata(fig,'fs_motion');
    valid_episodes = ...
        onset_times >= min_time-1e-9 & ...
        onset_times <= max_time+1e-9;
    onset_times = onset_times(valid_episodes);
    end_times = end_times(valid_episodes);
    % Comparaison stricte, avec une petite tolerance numerique :
    % un deuxieme clic avance meme si le curseur est sur le debut exact.
    tolerance = min(1e-6,1e-3/fs_motion);
    if direction < 0
        % Depuis la fin d'un episode, la fleche gauche doit aller
        % au PRECEDENT episode, sans relancer celui qui vient de finir.
        last_onset = getappdata(fig,'speed_active_last_onset_time');
        if ~isempty(last_onset) && isscalar(last_onset) && ...
                isfinite(last_onset) && ...
                any(abs(end_times-current_time) <= tolerance & ...
                    abs(onset_times-last_onset) <= tolerance)
            current_time = last_onset;
        end
        idx = find(onset_times < current_time-tolerance,1,'last');
    else
        idx = find(onset_times > current_time+tolerance,1,'first');
    end
    if isempty(idx)
        return;
    end
    % Les fleches ne lancent pas de film et conservent la vue courante.
    seek_shared_movie_time(fig,onset_times(idx));
    stop_time = min(end_times(idx),max_time);
    setappdata(fig,'speed_active_last_onset_time',onset_times(idx));
    setappdata(fig,'speed_active_stop_time',stop_time);
end
function movie_selection_changed(fig,src,kind)
    % Les boutons a etat selectionnent uniquement le contenu du pop-up.
    % Elles ne modifient jamais les images affichees dans le tuner.
    if isempty(fig) || ~ishghandle(fig) || isempty(src) || ~ishghandle(src)
        return;
    end
    was_playing = movie_is_playing(fig);
    if was_playing, pause_shared_movie(fig); end
    value = logical(get(src,'Value'));
    switch kind
        case 'cell'
            setappdata(fig,'movie_cell_enabled',value);
        case 'full'
            setappdata(fig,'movie_full_enabled',value);
        case 'behavior'
            setappdata(fig,'movie_behavior_enabled',value);
        otherwise
            return;
    end
    update_movie_controls(fig);

    % Un clic sur un bouton Film suffit :
    % - premier film selectionne -> ouverture immediate du pop-up ;
    % - film supplementaire -> ajout/reconfiguration du meme pop-up ;
    % - bouton relache -> retrait du film ;
    % - plus aucun film selectionne -> fermeture du pop-up.
    if ~movie_popup_selection_available(fig)
        if full_movie_popup_is_open(fig)
            close_full_movie_popup(fig,[]);
        end
        return;
    end

    if ~full_movie_popup_is_open(fig)
        open_full_movie_popup(fig);
    else
        configure_movie_popup_layout(fig);
        t = getappdata(fig,'shared_movie_time');
        if isempty(t) || ~isscalar(t) || ~isfinite(t), t=0; end
        seek_shared_movie_time(fig,t);
        if was_playing, play_shared_movie(fig); end
    end
end

function tf = movie_popup_selection_available(fig)
    [a,b,c] = get_movie_popup_selection(fig);
    tf = a || b || c;
end
function tf = movie_playback_available(fig)
    % Une lecture n'existe que dans le pop-up.
    tf = full_movie_popup_is_open(fig) && movie_popup_selection_available(fig);
end
function update_movie_controls(fig)
    if isempty(fig) || ~ishghandle(fig), return; end
    calcium_ok = isappdata(fig,'roi_movie_available') && ...
        logical(getappdata(fig,'roi_movie_available'));
    behavior_ok = isappdata(fig,'behavior_movie_available') && ...
        logical(getappdata(fig,'behavior_movie_available'));
    h = findobj(fig,'Tag','cb_movie_cell');
    if ~isempty(h), set(h(1),'Enable',on_off(calcium_ok)); end
    h = findobj(fig,'Tag','cb_movie_full');
    if ~isempty(h), set(h(1),'Enable',on_off(calcium_ok)); end
    h = findobj(fig,'Tag','cb_movie_behavior');
    if ~isempty(h), set(h(1),'Enable',on_off(behavior_ok)); end
    h = findobj(fig,'Tag','cb_movie_population_overlays');
    if ~isempty(h), set(h(1),'Enable',on_off(calcium_ok)); end

    playing = movie_is_playing(fig);
    hPopupPlay = [];
    if isappdata(fig,'full_movie_popup_play_button')
        hPopupPlay = getappdata(fig,'full_movie_popup_play_button');
    end
    if ~isempty(hPopupPlay) && isgraphics(hPopupPlay)
        if playing
            set(hPopupPlay,'String',char(9208),'TooltipString','Pause','Enable','on');
        else
            set(hPopupPlay,'String',char(9654),'TooltipString','Lecture', ...
                'Enable',on_off(movie_playback_available(fig)));
        end
    end
end
function pause_shared_movie(fig)
    % Pause manuelle : laisser la frame ROI a l'ecran, ne pas remettre
    % l'image moyenne avant un changement de cellule ou un seek manuel.
    if isempty(fig) || ~ishghandle(fig)
        return;
    end
    pause_roi_movie(fig);
    pause_behavior_movie(fig);
    update_movie_controls(fig);
end
function toggle_shared_movie(fig)
    % Compatibilite avec d'eventuels appels historiques.
    if isempty(fig) || ~ishghandle(fig)
        return;
    end
    if getappdata(fig,'roi_movie_playing') || ...
            getappdata(fig,'behavior_movie_playing')
        pause_shared_movie(fig);
    else
        play_shared_movie(fig);
    end
end
function play_shared_movie(fig)
    if isempty(fig) || ~ishghandle(fig) || ~movie_playback_available(fig), return; end
    if movie_is_playing(fig), return; end
    stop_time = getappdata(fig,'speed_active_stop_time');
    if ~isempty(stop_time) && isscalar(stop_time) && isfinite(stop_time)
        current_time = getappdata(fig,'shared_movie_time');
        if ~isempty(current_time) && isscalar(current_time) && ...
                isfinite(current_time) && current_time >= stop_time-1e-9
            seek_shared_movie_time(fig,stop_time);
            setappdata(fig,'speed_active_stop_time',[]);
            update_movie_controls(fig);
            return;
        end
    end
    % Memoriser systematiquement la position exacte au moment de Play.
    % La fleche gauche du pop-up y revient en priorite, puis reprend ensuite
    % la navigation habituelle entre les episodes speed_active.
    preplay_time = getappdata(fig,'shared_movie_time');
    if ~isempty(preplay_time) && isscalar(preplay_time) && isfinite(preplay_time)
        setappdata(fig,'movie_preplay_return_time',preplay_time);
    else
        setappdata(fig,'movie_preplay_return_time',[]);
    end
    setappdata(fig,'manual_movie_seek_pending',false);
    [use_cell,use_full,use_behavior] = get_movie_popup_selection(fig);
    setappdata(fig,'roi_movie_visible',use_cell);
    setappdata(fig,'full_movie_visible',use_full);
    if use_behavior
        toggle_behavior_movie(fig);
    elseif use_cell || use_full
        toggle_roi_movie(fig);
    end
    update_movie_controls(fig);
end
function reached = stop_at_speed_active_end(fig,t_next)
    % Meme en lecture adaptative sans saut de frame, atteindre la fin exacte
    % de l'episode et afficher sa derniere image avant l'arret.
    reached = false;
    stop_time = getappdata(fig,'speed_active_stop_time');
    if isempty(stop_time) || ~isscalar(stop_time) || ...
            ~isfinite(stop_time) || t_next < stop_time - 1e-9
        return;
    end
    seek_shared_movie_time(fig,stop_time);
    pause_roi_movie(fig);
    pause_behavior_movie(fig);
    % Conserver la derniere frame : seules les commandes de navigation
    % cellulaire restaurent explicitement les meanImg.
    setappdata(fig,'speed_active_stop_time',[]);
    reached = true;
end
function update_shared_movie_button(fig)
    % Synchroniser les commandes du panneau principal et le bouton unique
    % Lecture/Pause du pop-up.
    update_movie_controls(fig);
end
function period_sec = movie_playback_period(~,target_fps)
    % Scheduler plus fin que la cadence video. Avec un tick de 25 ms, une
    % source proche de 30 Hz ne pouvait etre servie qu'un tick sur deux
    % (~20 Hz). On echantillonne ici au moins ~4 fois plus vite que la
    % cadence cible, avec une borne raisonnable pour ne pas surcharger MATLAB.
    if nargin < 2 || isempty(target_fps) || ~isscalar(target_fps) || ...
            ~isfinite(target_fps) || target_fps <= 0
        target_fps = 30;
    end
    period_sec = min(0.010,max(0.004,0.25/double(target_fps)));
end
function start_adaptive_movie_playback(fig,master,source_fps)
    % Initialiser une mesure neuve a chaque demarrage / changement de film.
    % Un seul timer maitre gere les deux films quand ils sont coches.
    hardware_fps_max = getappdata(fig,'movie_playback_fps_max');
    if ~isscalar(hardware_fps_max) || ~isfinite(hardware_fps_max) || ...
            hardware_fps_max <= 0
        hardware_fps_max = 20;
    end
    if ~isscalar(source_fps) || ~isfinite(source_fps) || source_fps <= 0
        source_fps = hardware_fps_max;
    end

    speed_factor = 1;
    if isappdata(fig,'movie_playback_speed_factor')
        speed_factor = getappdata(fig,'movie_playback_speed_factor');
    end
    if ~isscalar(speed_factor) || ~isfinite(speed_factor)
        speed_factor = 1;
    end
    speed_factor = max(0.25,min(2,double(speed_factor)));

    user_fps_max = min(source_fps*speed_factor,hardware_fps_max);
    user_fps_max = max(0.1,user_fps_max);
    state = struct( ...
        'master',master, ...
        'source_fps',source_fps, ...
        'hardware_fps_max',hardware_fps_max, ...
        'fps_max',user_fps_max, ...
        'target_fps',user_fps_max, ...
        'avg_render_s',[], ...
        'last_frame_clock',tic, ...
        'busy',false);
    setappdata(fig,'movie_playback_adaptive',state);
end
function adaptive_movie_tick(fig,master)
    % Mesurer le travail complet (lecture TIFF, rendu ROI + camera, curseur)
    % pour adapter la vitesse de lecture aux performances reelles.
    % Le timer est un scheduler ; il ne change jamais le numero de frame.
    if isempty(fig) || ~ishghandle(fig) || ...
            ~isappdata(fig,'movie_playback_adaptive')
        return;
    end
    state = getappdata(fig,'movie_playback_adaptive');
    if isempty(state) || ~strcmp(state.master,master) || state.busy
        return;
    end
    if toc(state.last_frame_clock) < 1/state.target_fps
        return;
    end
    state.busy = true;
    frame_clock = tic;
    setappdata(fig,'movie_playback_adaptive',state);
    frame_field = 'roi_movie_frame';
    if strcmp(master,'behavior')
        frame_field = 'behavior_movie_frame';
    end
    previous_frame = getappdata(fig,frame_field);
    try
        if strcmp(master,'behavior')
            advance_behavior_movie(fig);
        else
            advance_roi_movie(fig);
        end
    catch ME
        % Ne jamais laisser un timer continuer indefiniment sur une frame
        % illisible ou une erreur graphique.
        if ishghandle(fig)
            if strcmp(master,'behavior')
                pause_behavior_movie(fig);
            else
                pause_roi_movie(fig);
            end
        end
        warning('peak_detection_tuner:AdaptiveMovieFrameFailed', ...
            'Lecture adaptative interrompue : %s',ME.message);
        return;
    end
    render_s = toc(frame_clock);
    if ~ishghandle(fig) || ~isappdata(fig,'movie_playback_adaptive')
        return;
    end
    state = getappdata(fig,'movie_playback_adaptive');
    if isempty(state) || ~strcmp(state.master,master)
        return;
    end
    playing_field = 'roi_movie_playing';
    if strcmp(master,'behavior')
        playing_field = 'behavior_movie_playing';
    end
    if ~getappdata(fig,playing_field)
        state.busy = false;
        setappdata(fig,'movie_playback_adaptive',state);
        return;
    end
    % Une lecture echouee ne doit pas declencher une boucle bloquee sur la
    % meme frame. Les fins de film et d'episode sont gerees par advance_*.
    current_frame = getappdata(fig,frame_field);
    if isequal(current_frame,previous_frame)
        if strcmp(master,'behavior')
            pause_behavior_movie(fig);
        else
            pause_roi_movie(fig);
        end
        warning('peak_detection_tuner:AdaptiveMovieNoProgress', ...
            'Film mis en pause : impossible d''avancer depuis la frame %d.', ...
            previous_frame);
        state.busy = false;
        setappdata(fig,'movie_playback_adaptive',state);
        return;
    end
    % Lissage exponentiel : reagir vite aux ralentissements et remonter
    % progressivement quand le disque / l'interface redevient disponible.
    if isempty(state.avg_render_s)
        state.avg_render_s = render_s;
    else
        alpha = 0.15;
        if render_s > state.avg_render_s
            alpha = 0.40;
        end
        state.avg_render_s = ...
            (1-alpha)*state.avg_render_s + alpha*render_s;
    end
    % Le Period du timer n'est pas du temps de rendu : l'ajouter ici
    % sous-estimait fortement la cadence soutenable. Seul le cout reel de
    % lecture + affichage limite la cadence. On garde 10 % de marge.
    sustainable_fps = 0.90 / max(0.001,state.avg_render_s);
    desired_fps = max(0.5,min(state.fps_max,sustainable_fps));
    % Eviter les changements brutaux, notamment lors d'une lecture reseau.
    if desired_fps < state.target_fps
        state.target_fps = max(desired_fps,0.70*state.target_fps);
    else
        state.target_fps = min(desired_fps,1.10*state.target_fps);
    end
    state.last_frame_clock = frame_clock;
    state.busy = false;
    setappdata(fig,'movie_playback_adaptive',state);
end
%% ===================== ROI MOVIE =====================
function toggle_roi_movie(fig)
    if isempty(fig) || ~ishghandle(fig) || ...
            ~(getappdata(fig,'movie_cell_enabled') || ...
              getappdata(fig,'movie_full_enabled'))
        return;
    end
    playing = false;
    if isappdata(fig,'roi_movie_playing')
        playing = ...
            logical( ...
                getappdata( ...
                    fig, ...
                    'roi_movie_playing'));
    end
    %==============================================================
    % PAUSE
    %==============================================================
    if playing
        pause_roi_movie(fig);
        return;
    end
    %==============================================================
    % CROP DE LA CELLULE COURANTE
    %==============================================================
    if ~isappdata(fig,'roi_crop_bounds')
        return;
    end
    crop_bounds = ...
        getappdata( ...
            fig, ...
            'roi_crop_bounds');
    if numel(crop_bounds) ~= 4 && ...
            ~getappdata(fig,'full_movie_visible')
        fprintf('Film calcique : ni crop ni vue plein champ disponible.\n');
        return;
    end
    %==============================================================
    % INDEXER LES REG_TIF
    %==============================================================
    movie_data = ...
        get_roi_movie_data(fig);
    if isempty(movie_data)
        fprintf( ...
            'ROI movie: aucun reg_tif disponible.\n');
        return;
    end
    %==============================================================
    %==============================================================
    % Reprendre au temps global commun (avec offset du plan).
    fs_plane = getappdata(fig,'fs_plane');
    fs_motion = getappdata(fig,'fs_motion');
    plane = getappdata(fig,'plane');
    t_start = getappdata(fig,'shared_movie_time');
    if isempty(t_start) || ~isfinite(t_start)
        t_start = (plane-1)/fs_motion;
    end
    pause_behavior_movie(fig); % un seul timer maitre a la fois
    seek_shared_movie_time(fig,t_start);
    % La recherche temporelle peut avoir recale les frames aux bornes.
    frame_idx = getappdata(fig,'roi_movie_frame');
    if frame_idx >= movie_data.nFrames
        seek_shared_movie_time(fig,(plane-1)/fs_motion);
        frame_idx = getappdata(fig,'roi_movie_frame');
    end
    %==============================================================
    % CADENCE D'AFFICHAGE : LECTURE RALENTIE, TEMPS SOURCE CONSERVE
    %==============================================================
    fs_plane = ...
        getappdata( ...
            fig, ...
            'fs_plane');
    if isempty(fs_plane) || ...
            ~isfinite(fs_plane) || ...
            fs_plane <= 0
        fs_plane = 10;
    end
    period_sec = movie_playback_period(fig,fs_plane);
    %==============================================================
    % SUPPRIMER UN ANCIEN TIMER
    %==============================================================
    old_timer = [];
    if isappdata(fig,'roi_movie_timer')
        old_timer = ...
            getappdata( ...
                fig, ...
                'roi_movie_timer');
    end
    if ~isempty(old_timer)
        try
            stop(old_timer);
        catch
        end
        try
            delete(old_timer);
        catch
        end
    end
    %==============================================================
    % TIMER DE LECTURE
    %==============================================================
    movie_timer = ...
        timer( ...
            'ExecutionMode', ...
            'fixedSpacing', ...
            'Period', ...
            period_sec, ...
            'BusyMode', ...
            'drop', ...
            'TimerFcn', ...
            @(~,~) adaptive_movie_tick(fig,'roi'));
    setappdata( ...
        fig, ...
        'roi_movie_timer', ...
        movie_timer);
    setappdata( ...
        fig, ...
        'roi_movie_playing', ...
        true);
    start_adaptive_movie_playback(fig,'roi',fs_plane);
    update_shared_movie_button(fig);
    try
        start(movie_timer);
    catch ME
        setappdata(fig,'roi_movie_playing',false);
        update_shared_movie_button(fig);
        warning('peak_detection_tuner:RoiTimerStartFailed', ...
            'Impossible de demarrer le film ROI : %s',ME.message);
    end
end
function advance_roi_movie(fig)
    if isempty(fig) || ...
            ~ishghandle(fig)
        return;
    end
    if ~isappdata(fig,'roi_movie_playing') || ...
            ~getappdata(fig,'roi_movie_playing')
        return;
    end
    movie_data = [];
    if isappdata(fig,'roi_movie_data')
        movie_data = ...
            getappdata( ...
                fig, ...
                'roi_movie_data');
    end
    if isempty(movie_data) || ...
            ~isstruct(movie_data) || ...
            ~isfield(movie_data,'nFrames')
        pause_roi_movie(fig);
        return;
    end
    frame_idx = 1;
    if isappdata(fig,'roi_movie_frame')
        frame_idx = ...
            getappdata( ...
                fig, ...
                'roi_movie_frame');
    end
    if isempty(frame_idx) || ...
            ~isfinite(frame_idx)
        frame_idx = 1;
    end
    frame_idx = ...
        round(frame_idx) + 1;
    fs_plane = getappdata(fig,'fs_plane');
    fs_motion = getappdata(fig,'fs_motion');
    plane = getappdata(fig,'plane');
    t_next = (plane-1)/fs_motion + (frame_idx-1)/fs_plane;
    if stop_at_speed_active_end(fig,t_next)
        return;
    end
    %==============================================================
    % FIN DE L'ENREGISTREMENT
    %==============================================================
    if frame_idx > movie_data.nFrames
        setappdata( ...
            fig, ...
            'roi_movie_frame', ...
            movie_data.nFrames);
        pause_roi_movie(fig);
        return;
    end
    t_max = getappdata(fig,'shared_movie_max_time');
    if ~isempty(t_max) && t_next > t_max + 1e-9
        pause_roi_movie(fig);
        return;
    end
    seek_shared_movie_time(fig,t_next);
end
function pause_roi_movie(fig)
    if isempty(fig) || ...
            ~ishghandle(fig)
        return;
    end
    movie_timer = [];
    if isappdata(fig,'roi_movie_timer')
        movie_timer = ...
            getappdata( ...
                fig, ...
                'roi_movie_timer');
    end
    if ~isempty(movie_timer)
        try
            stop(movie_timer);
        catch
        end
    end
    setappdata( ...
        fig, ...
        'roi_movie_playing', ...
        false);
    update_shared_movie_button(fig);
end
function reset_roi_movie_display(fig)
    if isempty(fig) || ...
            ~ishghandle(fig)
        return;
    end
    movie_timer = [];
    if isappdata(fig,'roi_movie_timer')
        movie_timer = ...
            getappdata( ...
                fig, ...
                'roi_movie_timer');
    end
    if ~isempty(movie_timer)
        try
            stop(movie_timer);
        catch
        end
        try
            delete(movie_timer);
        catch
        end
    end
    setappdata(fig,'roi_movie_timer',[]);
    setappdata(fig,'roi_movie_playing',false);
    setappdata(fig,'roi_movie_frame',1);
    setappdata(fig,'roi_movie_hImg',[]);
    setappdata(fig,'roi_movie_clim',[]);
    setappdata(fig,'roi_crop_bounds',[]);
    setappdata(fig,'full_movie_visible',false);
    setappdata(fig,'full_movie_hImg',[]);
    %==============================================================
    % Le curseur partage reste visible pendant la navigation cellulaire.
    % La camera conserve son temps et son image.
    %==============================================================
    % roi_movie_data n'est volontairement PAS supprime :
    % les fichiers TIFF et imfinfo sont les memes pour toutes les
    % cellules du plan et ne doivent pas etre reindexes a chaque cellule.
    update_shared_movie_button(fig);
end
function movie_data = get_roi_movie_data(fig)
    movie_data = [];
    %==============================================================
    % DEJA INDEXE POUR CE PLAN
    %==============================================================
    if isappdata(fig,'roi_movie_data')
        movie_data_saved = ...
            getappdata( ...
                fig, ...
                'roi_movie_data');
        if ~isempty(movie_data_saved) && ...
                isstruct(movie_data_saved) && ...
                isfield(movie_data_saved,'nFrames') && ...
                movie_data_saved.nFrames > 0
            movie_data = ...
                movie_data_saved;
            return;
        end
    end
    %==============================================================
    % TROUVER LE DOSSIER REG_TIF
    %==============================================================
    reg_tif_dir = ...
        find_roi_reg_tif_folder(fig);
    if isempty(reg_tif_dir)
        return;
    end
    files = ...
        dir( ...
            fullfile( ...
                reg_tif_dir, ...
                '*.tif'));
    if isempty(files)
        fprintf( ...
            'ROI movie: aucun TIFF dans %s\n', ...
            reg_tif_dir);
        return;
    end
    %==============================================================
    % TRI file000.tif, file001.tif, ...
    %==============================================================
    numbers = ...
        nan( ...
            numel(files), ...
            1);
    for k = 1:numel(files)
        tok = ...
            regexp( ...
                files(k).name, ...
                'file(\d+)', ...
                'tokens', ...
                'once');
        if isempty(tok)
            numbers(k) = Inf;
        else
            numbers(k) = ...
                str2double(tok{1});
        end
    end
    [~,ord] = ...
        sort(numbers);
    files = ...
        files(ord);
    fullPaths = ...
        fullfile( ...
            reg_tif_dir, ...
            {files.name});
    %==============================================================
    % NOMBRE DE PAGES PAR TIFF
    %==============================================================
    infos = ...
        cell( ...
            numel(fullPaths), ...
            1);
    pagesPerFile = ...
        zeros( ...
            numel(fullPaths), ...
            1);
    for k = 1:numel(fullPaths)
        infos{k} = ...
            imfinfo( ...
                fullPaths{k});
        pagesPerFile(k) = ...
            numel( ...
                infos{k});
    end
    cumulativePages = ...
        cumsum( ...
            pagesPerFile);
    if isempty(cumulativePages) || ...
            cumulativePages(end) < 1
        return;
    end
    movie_data = struct();
    movie_data.reg_tif_dir = ...
        reg_tif_dir;
    movie_data.fullPaths = ...
        fullPaths;
    movie_data.infos = ...
        infos;
    movie_data.pagesPerFile = ...
        pagesPerFile;
    movie_data.cumulativePages = ...
        cumulativePages;
    nFramesAvailable = ...
        cumulativePages(end);
    nFramesAnalysis = ...
        nFramesAvailable;
    if isappdata(fig,'total_frame_count')
        nFramesTmp = ...
            getappdata( ...
                fig, ...
                'total_frame_count');
        if ~isempty(nFramesTmp) && ...
                isfinite(nFramesTmp) && ...
                nFramesTmp >= 1
            nFramesAnalysis = ...
                round(nFramesTmp);
        end
    end
    movie_data.nFrames = ...
        min( ...
            nFramesAvailable, ...
            nFramesAnalysis);
    setappdata( ...
        fig, ...
        'roi_movie_data', ...
        movie_data);
    fprintf( ...
        'ROI movie: %d frames trouvees dans %d fichiers TIFF.\n', ...
        movie_data.nFrames, ...
        numel(fullPaths));
end
function reg_tif_dir = find_roi_reg_tif_folder(fig)
    reg_tif_dir = '';
    if ~isappdata(fig,'suite2p_path')
        return;
    end
    suite2p_path = ...
        getappdata(fig,'suite2p_path');
    suite2p_path = ...
        char(string(suite2p_path));
    reg_tif_dir = ...
        fullfile( ...
            suite2p_path, ...
            'reg_tif');
    if ~isfolder(reg_tif_dir)
        fprintf( ...
            'reg_tif introuvable :\n%s\n', ...
            reg_tif_dir);
        reg_tif_dir = '';
    end
end
function I = read_roi_movie_frame_fast(fig,movie_data,fileIdx,pageIdx)
    % Lecture rapide du reg_tif : conserver le fichier TIFF courant ouvert
    % pendant la lecture sequentielle. imread() rouvre/reparse le fichier a
    % chaque frame et devient vite le goulet d'etranglement du popup.
    I = [];
    tifObj = [];
    current_file = [];
    current_page = [];
    if isappdata(fig,'roi_movie_tiff')
        tifObj = getappdata(fig,'roi_movie_tiff');
    end
    if isappdata(fig,'roi_movie_tiff_file_idx')
        current_file = getappdata(fig,'roi_movie_tiff_file_idx');
    end
    if isappdata(fig,'roi_movie_tiff_page_idx')
        current_page = getappdata(fig,'roi_movie_tiff_page_idx');
    end
    need_open = isempty(tifObj) || ~isa(tifObj,'Tiff') || ...
        isempty(current_file) || current_file ~= fileIdx;
    if need_open
        close_roi_movie_reader(fig);
        tifObj = Tiff(movie_data.fullPaths{fileIdx},'r');
        setappdata(fig,'roi_movie_tiff',tifObj);
        setappdata(fig,'roi_movie_tiff_file_idx',fileIdx);
        current_page = [];
    end
    try
        if ~isempty(current_page) && pageIdx == current_page + 1
            nextDirectory(tifObj);
        elseif isempty(current_page) || pageIdx ~= current_page
            setDirectory(tifObj,pageIdx);
        end
        I = read(tifObj);
        setappdata(fig,'roi_movie_tiff_page_idx',pageIdx);
    catch primaryME
        % Une pile TIFF exotique peut ne pas etre navigable par Tiff.
        % Revenir ponctuellement a imread pour conserver la compatibilite.
        close_roi_movie_reader(fig);
        try
            I = imread(movie_data.fullPaths{fileIdx},pageIdx, ...
                'Info',movie_data.infos{fileIdx});
        catch
            rethrow(primaryME);
        end
    end
end
function I = read_roi_movie_frame_at_index(fig,movie_data,frame_index)
    % Conversion de l'indice global vers la page de l'un des reg_tif.
    file_idx = find(movie_data.cumulativePages>=frame_index,1,'first');
    if isempty(file_idx)
        error('peak_detection_tuner:MovieFrameOutsideStack', ...
            'Frame %d absente des reg_tif.',frame_index);
    end
    if file_idx==1
        page_idx = frame_index;
    else
        page_idx = frame_index-movie_data.cumulativePages(file_idx-1);
    end
    I = read_roi_movie_frame_fast(fig,movie_data,file_idx,page_idx);
end

function I = read_roi_movie_frame_averaged(fig,movie_data,frame_index)
    % Moyenne GLISSANTE des N dernieres frames, finissant sur frame_index.
    % Le curseur/slider/timer restent indices sur les frames d'origine.
    % Le meme champ moyen est ensuite utilise pour la vue complete et ROI.
    N = getappdata(fig,'movie_frame_average_factor');
    if isempty(N) || ~isscalar(N) || ~isfinite(N) || ...
            ~ismember(N,[1 8 16 32])
        N = 1;
    end
    if N==1
        I = read_roi_movie_frame_at_index(fig,movie_data,frame_index);
        return;
    end

    first_frame = max(1,frame_index-N+1);
    cache = getappdata(fig,'roi_movie_average_cache');
    valid_cache = isstruct(cache) && ...
        isfield(cache,'factor') && cache.factor==N && ...
        isfield(cache,'first_frame') && isfield(cache,'last_frame') && ...
        isfield(cache,'frames') && isfield(cache,'sum_image');

    if valid_cache && cache.last_frame==frame_index && ...
            cache.first_frame==first_frame
        % Un seek vers la meme frame ne doit pas relire 8/16/32 images.
        I = cache.sum_image/numel(cache.frames);
        return;
    end

    if valid_cache && cache.last_frame+1==frame_index && ...
            first_frame>=cache.first_frame
        % Lecture sequentielle : une seule nouvelle frame TIFF par tick.
        % Les N-1 images communes a deux fenetres sont reutilisees.
        new_frame = read_roi_movie_frame_at_index(fig,movie_data,frame_index);
        if isequal(size(new_frame),size(cache.sum_image))
            cache.frames{end+1} = new_frame;
            cache.sum_image = cache.sum_image+double(new_frame);
            while cache.first_frame < first_frame
                cache.sum_image = cache.sum_image-double(cache.frames{1});
                cache.frames(1) = [];
                cache.first_frame = cache.first_frame+1;
            end
            cache.last_frame = frame_index;
            setappdata(fig,'roi_movie_average_cache',cache);
            I = cache.sum_image/numel(cache.frames);
            return;
        end
    end

    % Premier affichage, saut dans le temps, changement de facteur :
    % reconstruire uniquement la fenetre utile, sans charger le film entier.
    frames = cell(1,frame_index-first_frame+1);
    sum_image = [];
    for idx = first_frame:frame_index
        raw = read_roi_movie_frame_at_index(fig,movie_data,idx);
        if isempty(sum_image)
            sum_image = zeros(size(raw),'double');
        elseif ~isequal(size(raw),size(sum_image))
            error('peak_detection_tuner:MovieFrameSizeMismatch', ...
                'Dimensions de frame reg_tif incompatibles.');
        end
        sum_image = sum_image+double(raw);
        frames{idx-first_frame+1} = raw;
    end
    cache = struct();
    cache.factor = N;
    cache.first_frame = first_frame;
    cache.last_frame = frame_index;
    cache.frames = frames;
    cache.sum_image = sum_image;
    setappdata(fig,'roi_movie_average_cache',cache);
    I = sum_image/numel(frames);
end

function close_roi_movie_reader(fig)
    if isempty(fig) || ~ishghandle(fig)
        return;
    end
    if isappdata(fig,'roi_movie_tiff')
        tifObj = getappdata(fig,'roi_movie_tiff');
        if ~isempty(tifObj)
            try
                close(tifObj);
            catch
            end
        end
    end
    setappdata(fig,'roi_movie_tiff',[]);
    setappdata(fig,'roi_movie_tiff_file_idx',[]);
    setappdata(fig,'roi_movie_tiff_page_idx',[]);
end

function show_roi_movie_frame( ...
        fig, ...
        frame_index, ...
        initialize_display) %#ok<INUSD>
    % Une frame reg_tif est lue une seule fois puis distribuee aux vues
    % calcium sélectionnés du pop-up. Aucun CData du tuner n'est modifie.
    if isempty(fig) || ~ishghandle(fig) || ~full_movie_popup_is_open(fig)
        return;
    end
    [use_cell,use_full,~] = get_movie_popup_selection(fig);
    if ~(use_cell || use_full), return; end
    movie_data = getappdata(fig,'roi_movie_data');
    if isempty(movie_data) || ~isstruct(movie_data) || ...
            ~isfield(movie_data,'nFrames') || movie_data.nFrames<1
        movie_data = get_roi_movie_data(fig);
    end
    if isempty(movie_data) || ~isstruct(movie_data), return; end

    frame_index = max(1,min(round(frame_index),movie_data.nFrames));
    try
        % 1x : frame brute ; 8x/16x/32x : moyenne glissante temporelle.
        % Une seule lecture/moyenne pour les deux films calciques.
        I = read_roi_movie_frame_averaged(fig,movie_data,frame_index);
    catch ME
        warning('ROI movie: impossible de lire frame %d : %s', ...
            frame_index,ME.message);
        return;
    end

    update_full_movie_popup_bad_frame_indicator(fig,frame_index);
    if use_full
        show_full_field_movie_frame(fig,I,frame_index,movie_data.nFrames);
    end

    if use_cell
        crop_bounds = getappdata(fig,'roi_crop_bounds');
        if numel(crop_bounds)==4
            xmin=max(1,round(crop_bounds(1)));
            xmax=min(size(I,2),round(crop_bounds(2)));
            ymin=max(1,round(crop_bounds(3)));
            ymax=min(size(I,1),round(crop_bounds(4)));
            if xmax>=xmin && ymax>=ymin
                cropImg=double(I(ymin:ymax,xmin:xmax));
                update_full_movie_popup_roi_frame( ...
                    fig,cropImg,frame_index,movie_data.nFrames,xmin,ymin);
            end
        end
    end
    setappdata(fig,'roi_movie_frame',frame_index);
    sync_full_movie_popup_frame_slider(fig,frame_index,movie_data.nFrames);
    drawnow nocallbacks;
end
function click_movie_graph(fig)
    % Clic gauche : afficher les frames correspondantes des films coches,
    % sans revenir aux meanImg de la cellule ou du champ complet.
    if ~ishghandle(fig) || ~strcmp(get(fig,'SelectionType'),'normal')
        return;
    end
    clicked = hittest(fig);
    if isempty(clicked) || ~isgraphics(clicked)
        return;
    end
    if strcmp(get(clicked,'Type'),'axes')
        ax = clicked;
    else
        ax = ancestor(clicked,'axes');
    end
    if isempty(ax) || ~isgraphics(ax)
        return;
    end
    allowed_axes = [getappdata(fig,'ax1'),getappdata(fig,'axF0'), ...
                    getappdata(fig,'axDev'),getappdata(fig,'axMotion'), ...
                    getappdata(fig,'axRaster')];
    if ~any(ax == allowed_axes)
        return;
    end
    cp = get(ax,'CurrentPoint');
    t_click = cp(1,1);
    y_click = cp(1,2);
    xl = xlim(ax);
    yl = ylim(ax);
    if ~isfinite(t_click) || ~isfinite(y_click) || ...
            t_click < min(xl) || t_click > max(xl) || ...
            y_click < min(yl) || y_click > max(yl)
        return;
    end
    prepare_manual_movie_seek(fig);
    seek_shared_movie_time(fig,t_click);
    mark_manual_movie_seek(fig);
end
function prepare_manual_movie_seek(fig)
    % Preparer le clic/drag sans restaurer les meanImg : conserver les
    % handles des films pour ne changer que leurs CData pendant le seek.
    if isempty(fig) || ~ishghandle(fig)
        return;
    end
    pause_roi_movie(fig);
    pause_behavior_movie(fig);
    setappdata(fig,'speed_active_stop_time',[]);
    setappdata(fig,'speed_active_last_onset_time',[]);
    setappdata(fig,'manual_movie_seek_pending',false);
    setappdata(fig,'movie_preplay_return_time',[]);
    crop = getappdata(fig,'roi_crop_bounds');
    calcium_available = getappdata(fig,'roi_movie_available');
    show_cell = getappdata(fig,'movie_cell_enabled') && ...
        calcium_available && numel(crop)==4;
    show_full = getappdata(fig,'movie_full_enabled') && calcium_available;
    setappdata(fig,'roi_movie_visible',show_cell);
    setappdata(fig,'full_movie_visible',show_full);
end
function mark_manual_movie_seek(fig)
    % Armer le point de retour uniquement apres un clic ou un relachement,
    % jamais pendant les ticks de lecture ou une navigation par episode.
    if isempty(fig) || ~ishghandle(fig)
        return;
    end
    t = getappdata(fig,'shared_movie_time');
    if ~isempty(t) && isscalar(t) && isfinite(t)
        setappdata(fig,'manual_movie_seek_pending',true);
    end
end
function seek_shared_movie_time(fig,t_requested)
    % Le temps/cursor du tuner reste navigable en permanence, mais les TIFF
    % ne sont lus que si le pop-up films est effectivement ouvert.
    if ~ishghandle(fig) || ~isscalar(t_requested) || ~isfinite(t_requested)
        return;
    end
    if ~full_movie_popup_is_open(fig)
        update_shared_movie_cursor(fig,t_requested);
        return;
    end
    fs_plane=getappdata(fig,'fs_plane');
    fs_motion=getappdata(fig,'fs_motion');
    plane=getappdata(fig,'plane');
    if ~isscalar(fs_plane) || ~isfinite(fs_plane) || fs_plane<=0 || ...
            ~isscalar(fs_motion) || ~isfinite(fs_motion) || fs_motion<=0 || ...
            ~isscalar(plane) || ~isfinite(plane)
        return;
    end
    [use_cell,use_full,use_behavior]=get_movie_popup_selection(fig);
    plane_offset=(plane-1)/fs_motion;
    t_min=-Inf; t_max=Inf;
    roi_data=[]; behavior_data=[];

    if use_cell || use_full
        roi_data=getappdata(fig,'roi_movie_data');
        if isempty(roi_data), roi_data=get_roi_movie_data(fig); end
        if isstruct(roi_data) && isfield(roi_data,'nFrames') && roi_data.nFrames>=1
            t_min=max(t_min,plane_offset);
            t_max=min(t_max,plane_offset+(roi_data.nFrames-1)/fs_plane);
        else
            roi_data=[];
        end
    end
    if use_behavior
        behavior_data=getappdata(fig,'behavior_movie_data');
        if isempty(behavior_data), behavior_data=get_behavior_movie_data(fig); end
        if isstruct(behavior_data) && isfield(behavior_data,'nFrames') && ...
                behavior_data.nFrames>=1
            t_min=max(t_min,0);
            t_max=min(t_max,(behavior_data.nFrames-1)/fs_motion);
        else
            behavior_data=[];
        end
    end
    if isempty(roi_data) && isempty(behavior_data)
        update_shared_movie_cursor(fig,t_requested);
        return;
    end
    if t_max<t_min, return; end
    t_requested=max(t_min,min(t_max,t_requested));
    setappdata(fig,'shared_movie_max_time',t_max);
    setappdata(fig,'roi_movie_visible',use_cell);
    setappdata(fig,'full_movie_visible',use_full);

    % Mettre a jour l'etat bad frame meme lorsque seul le film comportement
    % est affiche. bad_segs est exprime dans les frames du plan calcium.
    bad_frame_index=round((t_requested-plane_offset)*fs_plane)+1;
    update_full_movie_popup_bad_frame_indicator(fig,bad_frame_index);

    if ~isempty(roi_data)
        roi_idx=round((t_requested-plane_offset)*fs_plane)+1;
        roi_idx=max(1,min(roi_data.nFrames,roi_idx));
        current_roi=getappdata(fig,'roi_movie_frame');
        h_cell=getappdata(fig,'full_movie_popup_roi_hImg');
        h_full=getappdata(fig,'full_movie_popup_hImg');
        missing_cell=use_cell && (isempty(h_cell) || ~isgraphics(h_cell,'image'));
        missing_full=use_full && (isempty(h_full) || ~isgraphics(h_full,'image'));
        if isempty(current_roi) || current_roi~=roi_idx || missing_cell || missing_full
            show_roi_movie_frame(fig,roi_idx,missing_cell || missing_full);
        end
    end
    if ~isempty(behavior_data)
        behavior_idx=round(t_requested*fs_motion)+1;
        behavior_idx=max(1,min(behavior_data.nFrames,behavior_idx));
        current_behavior=getappdata(fig,'behavior_movie_frame');
        h_behavior=getappdata(fig,'full_movie_popup_behavior_hImg');
        missing_behavior=isempty(h_behavior) || ~isgraphics(h_behavior,'image');
        if isempty(current_behavior) || current_behavior~=behavior_idx || missing_behavior
            show_behavior_movie_frame(fig,behavior_idx,missing_behavior);
        end
    end
    update_shared_movie_cursor(fig,t_requested);
    sync_full_movie_popup_frame_slider(fig,[],[]);
end
function tf = movie_is_playing(fig)
    tf = false;
    if isempty(fig) || ~ishghandle(fig)
        return;
    end
    if isappdata(fig,'roi_movie_playing')
        tf = tf || logical(getappdata(fig,'roi_movie_playing'));
    end
    if isappdata(fig,'behavior_movie_playing')
        tf = tf || logical(getappdata(fig,'behavior_movie_playing'));
    end
end
function tf = movie_aux_update_due(fig,key,period_s)
    tf = true;
    if isempty(fig) || ~ishghandle(fig)
        return;
    end
    if nargin < 3 || isempty(period_s) || ~isfinite(period_s) || period_s<=0
        period_s = 0.08;
    end
    last_clock = [];
    if isappdata(fig,key)
        last_clock = getappdata(fig,key);
    end
    if isempty(last_clock)
        setappdata(fig,key,tic);
        return;
    end
    try
        elapsed = toc(last_clock);
    catch
        elapsed = Inf;
    end
    if elapsed >= period_s
        setappdata(fig,key,tic);
        tf = true;
    else
        tf = false;
    end
end

function update_shared_movie_cursor(fig,t_global)
    % Un unique marqueur temporel commun sur les axes. Le TEMPS logique est
    % mis a jour a chaque frame ; pendant Play, le rendu des xline est
    % decime (~12 Hz) pour ne pas voler du temps au film plein champ.
    if ~ishghandle(fig) || ~isscalar(t_global) || ~isfinite(t_global)
        return;
    end
    setappdata(fig,'shared_movie_time',t_global);
    if movie_is_playing(fig) && ...
            ~movie_aux_update_due(fig,'movie_cursor_ui_clock',0.08)
        return;
    end
    axes_fields = {'ax1','axF0','axDev','axMotion','axRaster'};
    cursor_fields = {'shared_movie_cursor','shared_movie_cursor_f0', ...
                     'shared_movie_cursor_dev','shared_movie_cursor_motion', ...
                     'shared_movie_cursor_raster'};
    for k=1:numel(axes_fields)
        ax = getappdata(fig,axes_fields{k});
        if isempty(ax) || ~isgraphics(ax)
            continue;
        end
        h = getappdata(fig,cursor_fields{k});
        if isempty(h) || ~isgraphics(h)
            h = xline(ax,t_global,'r-','LineWidth',1.6);
            set(h, ...
                'HitTest','on', ...
                'PickableParts','visible', ...
                'ButtonDownFcn',@(~,~) start_shared_cursor_drag(fig,ax));
            setappdata(fig,cursor_fields{k},h);
        else
            h.Value = t_global;
            set(h, ...
                'HitTest','on', ...
                'PickableParts','visible', ...
                'ButtonDownFcn',@(~,~) start_shared_cursor_drag(fig,ax));
        end
    end
    sync_metrics_time_cursor(fig,t_global);
end
function start_shared_cursor_drag(fig,source_ax)
    % Drag-and-drop du curseur temporel commun. Cliquer une des lignes
    % rouges permet de la glisser ; les cinq axes et les films integres
    % restent synchronises pendant le mouvement.
    if isempty(fig) || ~ishghandle(fig) || ...
            isempty(source_ax) || ~isgraphics(source_ax,'axes')
        return;
    end
    prepare_manual_movie_seek(fig);
    setappdata(fig,'shared_cursor_old_motion_fcn',get(fig,'WindowButtonMotionFcn'));
    setappdata(fig,'shared_cursor_old_up_fcn',get(fig,'WindowButtonUpFcn'));
    setappdata(fig,'shared_cursor_drag_active',true);
    setappdata(fig,'shared_cursor_drag_source_ax',source_ax);
    set(fig,'WindowButtonMotionFcn',@(~,~) drag_shared_cursor(fig));
    set(fig,'WindowButtonUpFcn',@(~,~) stop_shared_cursor_drag(fig));
    drag_shared_cursor(fig);
end
function drag_shared_cursor(fig)
    if isempty(fig) || ~ishghandle(fig) || ...
            ~isappdata(fig,'shared_cursor_drag_active') || ...
            ~getappdata(fig,'shared_cursor_drag_active')
        return;
    end
    ax = getappdata(fig,'shared_cursor_drag_source_ax');
    if isempty(ax) || ~isgraphics(ax,'axes')
        return;
    end
    cp = get(ax,'CurrentPoint');
    if isempty(cp) || ~isfinite(cp(1,1))
        return;
    end
    xl = xlim(ax);
    t = max(min(xl),min(max(xl),double(cp(1,1))));
    seek_shared_movie_time(fig,t);
end
function stop_shared_cursor_drag(fig)
    % La position au RELACHEMENT est prioritaire sur le dernier
    % WindowButtonMotionFcn (qui peut ne pas avoir ete execute).
    if isempty(fig) || ~ishghandle(fig)
        return;
    end
    drag_active = isappdata(fig,'shared_cursor_drag_active') && ...
        getappdata(fig,'shared_cursor_drag_active');
    t_release = NaN;
    if drag_active && isappdata(fig,'shared_cursor_drag_source_ax')
        ax = getappdata(fig,'shared_cursor_drag_source_ax');
        t_release = shared_cursor_time_at_release(fig,ax);
    end
    % Restaurer les callbacks AVANT le seek final pour eviter toute
    % reentree durant un rafraichissement de film ou un drawnow.
    setappdata(fig,'shared_cursor_drag_active',false);
    old_motion = [];
    old_up = [];
    if isappdata(fig,'shared_cursor_old_motion_fcn')
        old_motion = getappdata(fig,'shared_cursor_old_motion_fcn');
    end
    if isappdata(fig,'shared_cursor_old_up_fcn')
        old_up = getappdata(fig,'shared_cursor_old_up_fcn');
    end
    set(fig,'WindowButtonMotionFcn',old_motion);
    set(fig,'WindowButtonUpFcn',old_up);
    setappdata(fig,'shared_cursor_drag_source_ax',[]);
    setappdata(fig,'shared_cursor_old_motion_fcn',[]);
    setappdata(fig,'shared_cursor_old_up_fcn',[]);
    if isfinite(t_release)
        % Dernier repositionnement impose par la souris AU LACHER.
        % seek_shared_movie_time synchronise les cinq traits et les films.
        seek_shared_movie_time(fig,t_release);
        mark_manual_movie_seek(fig);
    elseif drag_active
        % Aucune coordonnee exploitable au relachement : conserver le
        % dernier temps synchronise par WindowButtonMotionFcn.
        mark_manual_movie_seek(fig);
    end
end
function t = shared_cursor_time_at_release(fig,ax)
    % Le CurrentPoint de l'axe peut rester sur le dernier mouvement
    % traite quand la souris est relachee hors de l'axe. Lire plutot
    % le CurrentPoint de la FIGURE, puis convertir ses pixels en temps.
    t = NaN;
    if isempty(fig) || ~ishghandle(fig) || ...
            isempty(ax) || ~isgraphics(ax,'axes')
        return;
    end
    old_units = get(fig,'Units');
    try
        if ~strcmpi(old_units,'pixels')
            set(fig,'Units','pixels');
        end
        mouse_px = get(fig,'CurrentPoint');
        if ~strcmpi(old_units,'pixels')
            set(fig,'Units',old_units);
        end
        % true : inclure tous les uipanels parents, jusqu'a la figure.
        ax_px = getpixelposition(ax,true);
        xl = xlim(ax);
        if numel(mouse_px)<2 || numel(ax_px)~=4 || ...
                ax_px(3)<=0 || numel(xl)~=2 || ...
                any(~isfinite(mouse_px(1:2))) || ...
                any(~isfinite(ax_px)) || any(~isfinite(xl)) || ...
                xl(2)<=xl(1)
            return;
        end
        fraction = (double(mouse_px(1))-ax_px(1))/ax_px(3);
        fraction = max(0,min(1,fraction));
        if strcmpi(get(ax,'XDir'),'reverse')
            fraction = 1-fraction;
        end
        t = xl(1) + fraction*(xl(2)-xl(1));
    catch
        % Remettre les unites de la figure meme en cas d'erreur.
        if ishghandle(fig)
            set(fig,'Units',old_units);
        end
        % Repli sur le CurrentPoint de l'axe si necessaire.
        if isgraphics(ax,'axes')
            cp = get(ax,'CurrentPoint');
            xl = xlim(ax);
            if ~isempty(cp) && isfinite(cp(1,1))
                t = max(xl(1),min(xl(2),double(cp(1,1))));
            end
        end
    end
end
%% ===================== BEHAVIOR MOVIE =====================
function toggle_behavior_movie(fig)
    if isempty(fig) || ~ishghandle(fig) || ...
            ~getappdata(fig,'movie_behavior_enabled')
        return;
    end
    playing = ...
        isappdata(fig,'behavior_movie_playing') && ...
        getappdata(fig,'behavior_movie_playing');
    %==============================================================
    % PAUSE
    %==============================================================
    if playing
        pause_behavior_movie(fig);
        return;
    end
    %==============================================================
    % OUVRIR LE TIFF SI NECESSAIRE
    %==============================================================
    movie_data = ...
        get_behavior_movie_data(fig);
    if isempty(movie_data)
        fprintf( ...
            'Behavior movie: cam_crop.tif indisponible.\n');
        return;
    end
    if ~isfield(movie_data,'nFrames') || ...
            isempty(movie_data.nFrames) || ...
            ~isfinite(movie_data.nFrames) || ...
            movie_data.nFrames <= 1
        warning( ...
            'peak_detection_tuner:BehaviorMovieSingleFrame', ...
            ['Behavior movie: une seule frame est autorisee. ' ...
             'Verifier behavior_frame_limit dans run_gcamp_peak_detection.']);
        return;
    end
    %==============================================================
    %==============================================================
    % Reprendre au temps global commun et synchroniser la ROI.
    t_start = getappdata(fig,'shared_movie_time');
    if isempty(t_start) || ~isfinite(t_start)
        t_start = 0;
    end
    pause_roi_movie(fig); % le timer camera devient le seul maitre
    seek_shared_movie_time(fig,t_start);
    frame_idx = getappdata(fig,'behavior_movie_frame');
    % Replay depuis le debut de l'intervalle commun, meme si le film
    % calcique se termine avant le film comportemental.
    t_max = getappdata(fig,'shared_movie_max_time');
    if ~isempty(t_max) && isfinite(t_max) && ...
            getappdata(fig,'shared_movie_time') >= t_max - 1e-9
        fs_motion = getappdata(fig,'fs_motion');
        plane = getappdata(fig,'plane');
        t_first = 0;
        if (getappdata(fig,'movie_cell_enabled') || ...
                getappdata(fig,'movie_full_enabled')) && ...
                ~isempty(getappdata(fig,'roi_movie_data'))
            t_first = (plane-1)/fs_motion;
        end
        seek_shared_movie_time(fig,t_first);
        frame_idx = getappdata(fig,'behavior_movie_frame');
    end
    %==============================================================
    % FREQUENCE CAMERA / MOTION
    %==============================================================
    fs_motion = ...
        getappdata( ...
            fig, ...
            'fs_motion');
    if isempty(fs_motion) || ...
            ~isfinite(fs_motion) || ...
            fs_motion <= 0
        fs_motion = 10;
    end
    % Scheduler court ; la cadence effective est auto-regulee en fonction
    % du temps necessaire pour lire et afficher les deux films.
    period_sec = movie_playback_period(fig,fs_motion);
    %==============================================================
    % SUPPRIMER ANCIEN TIMER
    %==============================================================
    old_timer = [];
    if isappdata(fig,'behavior_movie_timer')
        old_timer = ...
            getappdata( ...
                fig, ...
                'behavior_movie_timer');
    end
    if ~isempty(old_timer)
        try
            stop(old_timer);
        catch
        end
        try
            delete(old_timer);
        catch
        end
    end
    %==============================================================
    % TIMER CAMERA : seul timer actif, la ROI suit son temps.
    %==============================================================
    movie_timer = ...
        timer( ...
            'ExecutionMode', ...
            'fixedSpacing', ...
            'Period', ...
            period_sec, ...
            'BusyMode', ...
            'drop', ...
            'TimerFcn', ...
            @(~,~) adaptive_movie_tick(fig,'behavior'));
    setappdata( ...
        fig, ...
        'behavior_movie_timer', ...
        movie_timer);
    setappdata( ...
        fig, ...
        'behavior_movie_playing', ...
        true);
    start_adaptive_movie_playback(fig,'behavior',fs_motion);
    update_shared_movie_button(fig);
    playback_state = getappdata(fig,'movie_playback_adaptive');
    fprintf( ...
        ['Behavior movie: frame %d / %d | acquisition %.3f Hz | ' ...
         'lecture adaptative (depart %.1f, plafond %.1f images/s).\n'], ...
        frame_idx, movie_data.nFrames, fs_motion, ...
        playback_state.target_fps, playback_state.fps_max);
    try
        start(movie_timer);
    catch ME
        setappdata(fig,'behavior_movie_playing',false);
        update_shared_movie_button(fig);
        warning( ...
            'peak_detection_tuner:BehaviorTimerStartFailed', ...
            'Impossible de demarrer le timer comportemental : %s', ...
            ME.message);
    end
end
function advance_behavior_movie(fig)
    if isempty(fig) || ...
            ~ishghandle(fig)
        return;
    end
    if ~isappdata(fig,'behavior_movie_playing') || ...
            ~getappdata(fig,'behavior_movie_playing')
        return;
    end
    movie_data = ...
        get_behavior_movie_data(fig);
    if isempty(movie_data)
        pause_behavior_movie(fig);
        return;
    end
    fs_motion = ...
        getappdata( ...
            fig, ...
            'fs_motion');
    if isempty(fs_motion) || ...
            ~isfinite(fs_motion) || ...
            fs_motion <= 0
        fs_motion = 10;
    end
    current_frame = 1;
    if isappdata(fig,'behavior_movie_frame')
        current_frame = ...
            getappdata( ...
                fig, ...
                'behavior_movie_frame');
    end
    % Ne jamais sauter de frames si une lecture TIFF ou un redraw tarde.
    frame_idx = round(current_frame) + 1;
    t_next = (frame_idx-1)/fs_motion;
    if stop_at_speed_active_end(fig,t_next)
        return;
    end
    %==============================================================
    % FIN DE LA PERIODE AUTORISEE
    %==============================================================
    if frame_idx > movie_data.nFrames
        if current_frame < movie_data.nFrames
            seek_shared_movie_time(fig,(movie_data.nFrames-1)/fs_motion);
        end
        setappdata( ...
            fig, ...
            'behavior_movie_frame', ...
            movie_data.nFrames);
        pause_behavior_movie(fig);
        return;
    end
    %==============================================================
    % LIRE DIRECTEMENT LA FRAME CIBLE
    %==============================================================
    t_max = getappdata(fig,'shared_movie_max_time');
    if ~isempty(t_max) && t_next > t_max + 1e-9
        pause_behavior_movie(fig);
        return;
    end
    seek_shared_movie_time(fig,t_next);
    ok = getappdata(fig,'behavior_movie_frame') == frame_idx;
    if ~ok
        % Le TIFF peut etre plus court que la limite temporelle estimee.
        % Dans ce cas on s'arrete proprement a la derniere frame lisible.
        movie_data.nFrames = ...
            max( ...
                1, ...
                current_frame);
        setappdata( ...
            fig, ...
            'behavior_movie_data', ...
            movie_data);
        pause_behavior_movie(fig);
    end
end
function pause_behavior_movie(fig)
    if isempty(fig) || ...
            ~ishghandle(fig)
        return;
    end
    movie_timer = [];
    if isappdata(fig,'behavior_movie_timer')
        movie_timer = ...
            getappdata( ...
                fig, ...
                'behavior_movie_timer');
    end
    if ~isempty(movie_timer)
        try
            stop(movie_timer);
        catch
        end
    end
    setappdata( ...
        fig, ...
        'behavior_movie_playing', ...
        false);
    update_shared_movie_button(fig);
end
function reset_behavior_movie_display( ...
        fig, ...
        close_tiff)
    if nargin < 2
        close_tiff = false;
    end
    if isempty(fig) || ...
            ~ishghandle(fig)
        return;
    end
    %==============================================================
    % TIMER
    %==============================================================
    movie_timer = [];
    if isappdata(fig,'behavior_movie_timer')
        movie_timer = ...
            getappdata( ...
                fig, ...
                'behavior_movie_timer');
    end
    if ~isempty(movie_timer)
        try
            stop(movie_timer);
        catch
        end
        try
            delete(movie_timer);
        catch
        end
    end
    setappdata(fig,'behavior_movie_timer',[]);
    setappdata(fig,'behavior_movie_playing',false);
    %==============================================================
    % TIFF
    %==============================================================
    if close_tiff && ...
            isappdata(fig,'behavior_movie_tiff')
        tifObj = ...
            getappdata( ...
                fig, ...
                'behavior_movie_tiff');
        if ~isempty(tifObj)
            try
                close(tifObj);
            catch
            end
        end
        setappdata(fig,'behavior_movie_tiff',[]);
        if isappdata(fig,'behavior_movie_fid')
            fid = ...
                getappdata( ...
                    fig, ...
                    'behavior_movie_fid');
            if ~isempty(fid) && ...
                    isscalar(fid) && ...
                    fid >= 0
                try
                    fclose(fid);
                catch
                end
            end
        end
        setappdata(fig,'behavior_movie_fid',[]);
        setappdata(fig,'behavior_movie_data',[]);
    end
    update_shared_movie_button(fig);
end
function movie_data = get_behavior_movie_data(fig)
    movie_data = [];
    if isempty(fig) || ...
            ~ishghandle(fig)
        return;
    end
    %==============================================================
    % DEJA OUVERT
    %==============================================================
    if isappdata(fig,'behavior_movie_data')
        saved_data = ...
            getappdata( ...
                fig, ...
                'behavior_movie_data');
        if ~isempty(saved_data) && ...
                isstruct(saved_data) && ...
                isfield(saved_data,'nFrames') && ...
                saved_data.nFrames >= 1
            movie_data = ...
                saved_data;
            return;
        end
    end
    %==============================================================
    % PATH
    %==============================================================
    if ~isappdata(fig,'behavior_movie_path')
        return;
    end
    movie_path = ...
        getappdata( ...
            fig, ...
            'behavior_movie_path');
    if isempty(movie_path) || ...
            exist(movie_path,'file') ~= 2
        return;
    end
    %==============================================================
    % LIMITE TEMPORELLE DEMANDEE
    %==============================================================
    nFrames = [];
    if isappdata(fig,'behavior_frame_limit')
        nFrames = ...
            getappdata( ...
                fig, ...
                'behavior_frame_limit');
    end
    if isempty(nFrames) || ...
            ~isfinite(nFrames) || ...
            nFrames < 1
        nFrames = 1;
    end
    nFrames = ...
        max( ...
            1, ...
            round(nFrames));
    %==============================================================
    % OUVRIR LE PREMIER IFD
    %
    % Fiji/ImageJ peut sauvegarder les grosses piles (>4 Go) sous
    % forme de stack contigue : une seule directory TIFF decrivant
    % la premiere image, puis toutes les images stockees a la suite.
    % Dans ce cas nextDirectory() echoue meme si le film contient
    % des milliers de frames.
    %==============================================================
    try
        tifObj = ...
            Tiff( ...
                movie_path, ...
                'r');
    catch ME
        warning( ...
            'peak_detection_tuner:BehaviorTiffOpenFailed', ...
            'Impossible d''ouvrir cam_crop.tif : %s', ...
            ME.message);
        return;
    end
    %==============================================================
    % METADONNEES DU PREMIER IFD
    %==============================================================
    try
        imageHeight = ...
            double( ...
                getTag( ...
                    tifObj, ...
                    'ImageLength'));
        imageWidth = ...
            double( ...
                getTag( ...
                    tifObj, ...
                    'ImageWidth'));
    catch ME
        try
            close(tifObj);
        catch
        end
        warning( ...
            'peak_detection_tuner:BehaviorTiffMetadataFailed', ...
            'Impossible de lire les dimensions de cam_crop.tif : %s', ...
            ME.message);
        return;
    end
    samplesPerPixel = 1;
    try
        samplesPerPixel = ...
            double( ...
                getTag( ...
                    tifObj, ...
                    'SamplesPerPixel'));
    catch
    end
    bitsPerSample = 8;
    try
        bitsPerSample = ...
            double( ...
                getTag( ...
                    tifObj, ...
                    'BitsPerSample'));
    catch
    end
    if numel(bitsPerSample) > 1
        bitsPerSample = bitsPerSample(1);
    end
    sampleFormat = 1;
    try
        sampleFormat = ...
            double( ...
                getTag( ...
                    tifObj, ...
                    'SampleFormat'));
    catch
    end
    if numel(sampleFormat) > 1
        sampleFormat = sampleFormat(1);
    end
    compression = 1;
    try
        compression = ...
            double( ...
                getTag( ...
                    tifObj, ...
                    'Compression'));
    catch
    end
    description = '';
    try
        description = ...
            getTag( ...
                tifObj, ...
                'ImageDescription');
    catch
    end
    %==============================================================
    % NOMBRE DE FRAMES DECLARE PAR IMAGEJ
    %==============================================================
    nFramesImageJ = [];
    if ~isempty(description)
        token = ...
            regexp( ...
                char(description), ...
                'images=(\d+)', ...
                'tokens', ...
                'once');
        if ~isempty(token)
            nFramesImageJ = ...
                str2double( ...
                    token{1});
            if isfinite(nFramesImageJ) && ...
                    nFramesImageJ >= 1
                nFrames = ...
                    min( ...
                        nFrames, ...
                        round(nFramesImageJ));
            end
        end
    end
    %==============================================================
    % TEST : TIFF MULTI-IFD CLASSIQUE OU STACK IMAGEJ CONTIGUE ?
    %==============================================================
    has_second_ifd = false;
    try
        nextDirectory(tifObj);
        has_second_ifd = true;
        setDirectory( ...
            tifObj, ...
            1);
    catch
        has_second_ifd = false;
        try
            setDirectory( ...
                tifObj, ...
                1);
        catch
        end
    end
    movie_data = ...
        struct();
    movie_data.path = ...
        movie_path;
    movie_data.nFrames = ...
        nFrames;
    movie_data.height = ...
        imageHeight;
    movie_data.width = ...
        imageWidth;
    movie_data.samplesPerPixel = ...
        samplesPerPixel;
    %==============================================================
    % CAS 1 : TIFF MULTI-IFD CLASSIQUE
    %==============================================================
    if has_second_ifd
        movie_data.reader_mode = ...
            'ifd';
        setappdata( ...
            fig, ...
            'behavior_movie_tiff', ...
            tifObj);
        setappdata( ...
            fig, ...
            'behavior_movie_fid', ...
            []);
        fprintf( ...
            ['Behavior movie: TIFF multi-IFD classique, ' ...
             '%d frames autorisees.\n'], ...
            movie_data.nFrames);
    %==============================================================
    % CAS 2 : STACK IMAGEJ CONTIGUE
    %==============================================================
    else
        %----------------------------------------------------------
        % La lecture brute n'est correcte que si les pixels sont
        % non compresses. Les cam_crop.tif ImageJ sont normalement
        % en TIFF non compresse.
        %----------------------------------------------------------
        if compression ~= 1
            try
                close(tifObj);
            catch
            end
            warning( ...
                'peak_detection_tuner:BehaviorContiguousCompressed', ...
                ['cam_crop.tif est une pile ImageJ contigue mais ' ...
                 'compressee. Lecture directe impossible ' ...
                 '(Compression=%d).'], ...
                compression);
            return;
        end
        stripOffsets = [];
        stripByteCounts = [];
        try
            stripOffsets = ...
                double( ...
                    getTag( ...
                        tifObj, ...
                        'StripOffsets'));
        catch
        end
        try
            stripByteCounts = ...
                double( ...
                    getTag( ...
                        tifObj, ...
                        'StripByteCounts'));
        catch
        end
        if isempty(stripOffsets)
            try
                close(tifObj);
            catch
            end
            warning( ...
                'peak_detection_tuner:BehaviorStripOffsetMissing', ...
                'Impossible de determiner StripOffsets dans cam_crop.tif.');
            return;
        end
        %----------------------------------------------------------
        % Classe MATLAB des pixels
        % SampleFormat TIFF :
        %   1 = unsigned integer
        %   2 = signed integer
        %   3 = IEEE floating point
        %----------------------------------------------------------
        matlabClass = '';
        switch sampleFormat
            case 1
                switch bitsPerSample
                    case 8
                        matlabClass = 'uint8';
                    case 16
                        matlabClass = 'uint16';
                    case 32
                        matlabClass = 'uint32';
                end
            case 2
                switch bitsPerSample
                    case 8
                        matlabClass = 'int8';
                    case 16
                        matlabClass = 'int16';
                    case 32
                        matlabClass = 'int32';
                end
            case 3
                switch bitsPerSample
                    case 32
                        matlabClass = 'single';
                    case 64
                        matlabClass = 'double';
                end
        end
        if isempty(matlabClass)
            try
                close(tifObj);
            catch
            end
            warning( ...
                'peak_detection_tuner:BehaviorPixelTypeUnsupported', ...
                ['Type pixel TIFF non gere : SampleFormat=%d, ' ...
                 'BitsPerSample=%d.'], ...
                sampleFormat, ...
                bitsPerSample);
            return;
        end
        %----------------------------------------------------------
        % Byte order du fichier TIFF
        %----------------------------------------------------------
        fid_header = ...
            fopen( ...
                movie_path, ...
                'r');
        if fid_header < 0
            try
                close(tifObj);
            catch
            end
            warning( ...
                'peak_detection_tuner:BehaviorRawOpenFailed', ...
                'Impossible d''ouvrir cam_crop.tif en lecture brute.');
            return;
        end
        byte_signature = ...
            fread( ...
                fid_header, ...
                2, ...
                '*uint8');
        fclose(fid_header);
        if isequal( ...
                byte_signature(:).', ...
                [73 73])
            machineFormat = ...
                'ieee-le';
        elseif isequal( ...
                byte_signature(:).', ...
                [77 77])
            machineFormat = ...
                'ieee-be';
        else
            machineFormat = ...
                'native';
        end
        bytesPerSample = ...
            bitsPerSample / 8;
        pixelsPerFrame = ...
            imageWidth * ...
            imageHeight * ...
            samplesPerPixel;
        frameBytes = ...
            pixelsPerFrame * ...
            bytesPerSample;
        pixelDataOffset = ...
            stripOffsets(1);
        %----------------------------------------------------------
        % Verification simple du premier IFD
        %----------------------------------------------------------
        if ~isempty(stripByteCounts)
            firstFrameBytes = ...
                sum( ...
                    stripByteCounts(:));
            if firstFrameBytes ~= frameBytes
                fprintf( ...
                    ['Behavior movie: note - StripByteCounts=%g, ' ...
                     'frameBytes=%g. Lecture ImageJ contigue tentee.\n'], ...
                    firstFrameBytes, ...
                    frameBytes);
            end
        end
        try
            close(tifObj);
        catch
        end
        fid = ...
            fopen( ...
                movie_path, ...
                'r', ...
                machineFormat);
        if fid < 0
            warning( ...
                'peak_detection_tuner:BehaviorRawOpenFailed', ...
                'Impossible d''ouvrir cam_crop.tif en lecture brute.');
            return;
        end
        movie_data.reader_mode = ...
            'imagej_contiguous';
        movie_data.pixelDataOffset = ...
            pixelDataOffset;
        movie_data.frameBytes = ...
            frameBytes;
        movie_data.pixelsPerFrame = ...
            pixelsPerFrame;
        movie_data.matlabClass = ...
            matlabClass;
        movie_data.machineFormat = ...
            machineFormat;
        setappdata( ...
            fig, ...
            'behavior_movie_tiff', ...
            []);
        setappdata( ...
            fig, ...
            'behavior_movie_fid', ...
            fid);
        fprintf( ...
            ['Behavior movie: pile ImageJ contigue detectee, ' ...
             'lecture brute frame par frame, %d frames autorisees'], ...
            movie_data.nFrames);
        if ~isempty(nFramesImageJ) && ...
                isfinite(nFramesImageJ)
            fprintf( ...
                ' (%d declarees par ImageJ)', ...
                round(nFramesImageJ));
        end
        fprintf('.\n');
    end
    setappdata( ...
        fig, ...
        'behavior_movie_data', ...
        movie_data);
end
function ok = show_behavior_movie_frame( ...
        fig, ...
        frame_index, ...
        initialize_display)
    % Le comportement est rendu uniquement dans le pop-up.
    ok=false;
    if isempty(fig) || ~ishghandle(fig) || ~full_movie_popup_is_open(fig) || ...
            ~getappdata(fig,'movie_behavior_enabled')
        return;
    end
    movie_data=get_behavior_movie_data(fig);
    if isempty(movie_data) || ~isstruct(movie_data) || ...
            ~isfield(movie_data,'reader_mode')
        return;
    end
    frame_index=max(1,min(round(frame_index),movie_data.nFrames));
    I=[];
    try
        switch movie_data.reader_mode
            case 'ifd'
                tifObj=getappdata(fig,'behavior_movie_tiff');
                if isempty(tifObj), return; end
                setDirectory(tifObj,frame_index);
                I=read(tifObj);
            case 'imagej_contiguous'
                fid=getappdata(fig,'behavior_movie_fid');
                if isempty(fid) || ~isscalar(fid) || fid<0, return; end
                frameOffset=movie_data.pixelDataOffset + ...
                    (frame_index-1)*movie_data.frameBytes;
                if fseek(fid,frameOffset,'bof')~=0
                    error('Impossible de positionner le fichier a l''offset %g.',frameOffset);
                end
                raw=fread(fid,movie_data.pixelsPerFrame, ...
                    ['*' movie_data.matlabClass]);
                if numel(raw)~=movie_data.pixelsPerFrame
                    error('Frame %d incomplete.',frame_index);
                end
                if movie_data.samplesPerPixel==1
                    I=reshape(raw,[movie_data.width,movie_data.height]).';
                else
                    I=reshape(raw,[movie_data.samplesPerPixel, ...
                        movie_data.width,movie_data.height]);
                    I=permute(I,[3 2 1]);
                end
            otherwise
                return;
        end
    catch ME
        warning('peak_detection_tuner:BehaviorFrameReadFailed', ...
            'Impossible de lire la frame comportementale %d : %s', ...
            frame_index,ME.message);
        return;
    end

    ax=getappdata(fig,'full_movie_popup_behavior_ax');
    if isempty(ax) || ~isgraphics(ax,'axes'), return; end
    hImg=getappdata(fig,'full_movie_popup_behavior_hImg');
    recreate=initialize_display || isempty(hImg) || ~isgraphics(hImg,'image');
    if recreate
        cla(ax);
        if ndims(I)==2
            hImg=imagesc(ax,I); colormap(ax,gray(256));
            v=double(I(isfinite(I)));
            clim_values=[];
            if ~isempty(v)
                lo=prctile(v,1); hi=prctile(v,99);
                if ~isfinite(lo) || ~isfinite(hi) || hi<=lo
                    lo=min(v); hi=max(v);
                end
                if isfinite(lo) && isfinite(hi)
                    if hi<=lo, hi=lo+max(1,abs(lo)*1e-3); end
                    clim_values=[lo hi]; clim(ax,clim_values);
                end
            end
            setappdata(fig,'full_movie_popup_behavior_clim',clim_values);
        else
            hImg=image(ax,I);
        end
        axis(ax,'image'); axis(ax,'off');
        setappdata(fig,'full_movie_popup_behavior_hImg',hImg);
    else
        set(hImg,'CData',I);
        if ndims(I)==2
            c=getappdata(fig,'full_movie_popup_behavior_clim');
            if isnumeric(c) && numel(c)==2 && all(isfinite(c)) && c(2)>c(1)
                clim(ax,c);
            end
        end
    end
    fs_motion=getappdata(fig,'fs_motion');
    if isempty(fs_motion) || ~isfinite(fs_motion) || fs_motion<=0, fs_motion=1; end
    time_sec=(frame_index-1)/fs_motion;
    if ~movie_is_playing(fig) || movie_aux_update_due(fig,'popup_behavior_title_clock',0.08)
        title(ax,sprintf('Comportement | frame %d / %d | %.2f s', ...
            frame_index,movie_data.nFrames,time_sec), ...
            'Interpreter','none','Color','w','FontWeight','bold');
    end
    if recreate
        update_popup_bad_frame_frames(fig);
    end
    setappdata(fig,'behavior_movie_frame',frame_index);
    sync_full_movie_popup_frame_slider(fig,frame_index,movie_data.nFrames);
    drawnow nocallbacks;
    ok=true;
end

%% ===================== SELECTION SUMMARY =====================
function [summary, migrated] = normalize_selection_summary(old_summary,nCells)
    % Migration vers le format minimal persistant :
    % manual_status, cutoff_status, effective_status, comment.
    % Les décisions manuelles compatibles sont toujours conservées.
    if nargin < 2 || isempty(nCells) || ~isscalar(nCells) || ...
            ~isfinite(nCells) || nCells < 0
        nCells = 0;
    end
    nCells = round(double(nCells));
    if ~isstruct(old_summary) || isempty(old_summary) || ...
            isempty(fieldnames(old_summary))
        summary = struct();
        migrated = false;
        return;
    end
    manual_status = zeros(nCells,1);
    cutoff_status = zeros(nCells,1);
    effective_status = zeros(nCells,1);
    if isfield(old_summary,'manual_status') && ...
            numel(old_summary.manual_status) == nCells
        tmp = double(old_summary.manual_status(:));
        ok = isfinite(tmp) & ismember(tmp,[-1 0 1]);
        manual_status(ok) = tmp(ok);
        if ~all(ok)
            warning('peak_detection_tuner:InvalidLegacyManualStatus', ...
                'Ancien manual_status : valeurs invalides remises à 0.');
        end
    elseif isfield(old_summary,'manual_status') && ...
            ~isempty(old_summary.manual_status) && nCells > 0
        % Ancien summary construit dans un referentiel cellulaire different
        % (typiquement des donnees anciennement filtrees/croppees).
        % Les indices ne peuvent pas etre remappes de facon fiable :
        % abandonner uniquement les anciennes decisions manuelles et
        % repartir avec un statut neutre dans le referentiel complet.
        warning('peak_detection_tuner:LegacyManualStatusSizeMismatch', ...
            ['Ancien manual_status incompatible (%d cellules) avec le ' ...
             'referentiel actuel (%d cellules) : anciennes decisions ' ...
             'manuelles ecrasees et manual_status reinitialise a 0.'], ...
            numel(old_summary.manual_status),nCells);
        manual_status = zeros(nCells,1);
    end
    if isfield(old_summary,'cutoff_status') && ...
            numel(old_summary.cutoff_status) == nCells
        tmp = double(old_summary.cutoff_status(:));
        ok = isfinite(tmp) & ismember(tmp,[-1 0 1]);
        cutoff_status(ok) = tmp(ok);
    end
    if isfield(old_summary,'effective_status') && ...
            numel(old_summary.effective_status) == nCells
        tmp = double(old_summary.effective_status(:));
        ok = isfinite(tmp) & ismember(tmp,[-1 0 1]);
        effective_status(ok) = tmp(ok);
    elseif isfield(old_summary,'valid_cells') && nCells > 0
        ids = round(double(old_summary.valid_cells(:)));
        ids = unique(ids(isfinite(ids) & ids>=1 & ids<=nCells),'stable');
        effective_status = -ones(nCells,1);
        effective_status(ids) = +1;
    else
        effective_status = -ones(nCells,1);
        effective_status(cutoff_status == +1) = +1;
        effective_status(manual_status == +1) = +1;
        effective_status(manual_status == -1) = -1;
    end
    summary = struct();
    summary.manual_status = manual_status;
    summary.cutoff_status = cutoff_status;
    summary.effective_status = effective_status;
    if isfield(old_summary,'comment')
        summary.comment = old_summary.comment;
    else
        summary.comment = '';
    end
    migrated = ~isequaln(old_summary,summary);
end
%% ===================== PSTH WHISKERS =====================
function show_tuner_psth_figure(tuner_fig)
    % PSTH de pics (et non de DF/F), aligne sur le debut de chaque periode
    % de stimulation. La heatmap correspond a la somme des pics dans chaque
    % bin, sur tous les essais retenus, pour chaque cellule selectionnee.
    if isempty(tuner_fig) || ~ishghandle(tuner_fig)
        return;
    end
    stim_segs = getappdata(tuner_fig,'stim_segs_time');
    if isempty(stim_segs) || size(stim_segs,2) < 2
        warndlg('Aucune periode de stimulation whiskers disponible.', ...
            'PSTH');
        return;
    end

    hFig = getappdata(tuner_fig,'psth_figure');
    if ~isempty(hFig) && isgraphics(hFig,'figure')
        figure(hFig);
        refresh_tuner_psth_figure(tuner_fig,hFig);
        return;
    end

    hFig = figure( ...
        'Name','PSTH - activite evoquee (whiskers)', ...
        'NumberTitle','off', ...
        'Color','w', ...
        'Units','normalized', ...
        'Position',[0.12 0.08 0.76 0.82], ...
        'MenuBar','none', ...
        'ToolBar','figure', ...
        'Tag','fig_tuner_psth');
    % Fenetre secondaire non modale, maintenue au-dessus du tuner.
    set_secondary_figure_always_on_top(hFig,true);
    setappdata(tuner_fig,'psth_figure',hFig);
    setappdata(hFig,'psth_tuner_figure',tuner_fig);
    set(hFig,'CloseRequestFcn', ...
        @(src,~) close_tuner_psth_figure(tuner_fig,src));

    % Parametres modifiables dans la fenetre, independants des parametres
    % de detection des pics du tuner.
    uicontrol('Parent',hFig,'Style','text','Units','normalized', ...
        'Position',[0.055 0.943 0.075 0.033], ...
        'String','Bin (s)', ...
        'BackgroundColor','w','HorizontalAlignment','right');
    hBin = uicontrol('Parent',hFig,'Style','edit','Units','normalized', ...
        'Position',[0.135 0.944 0.07 0.036], ...
        'String','0.20','BackgroundColor','w', ...
        'Tag','psth_bin_s');
    uicontrol('Parent',hFig,'Style','text','Units','normalized', ...
        'Position',[0.225 0.943 0.078 0.033], ...
        'String','Avant (s)', ...
        'BackgroundColor','w','HorizontalAlignment','right');
    hBefore = uicontrol('Parent',hFig,'Style','edit','Units','normalized', ...
        'Position',[0.308 0.944 0.07 0.036], ...
        'String','2','BackgroundColor','w', ...
        'Tag','psth_before_s');
    uicontrol('Parent',hFig,'Style','text','Units','normalized', ...
        'Position',[0.398 0.943 0.079 0.033], ...
        'String','Apres (s)', ...
        'BackgroundColor','w','HorizontalAlignment','right');
    hAfter = uicontrol('Parent',hFig,'Style','edit','Units','normalized', ...
        'Position',[0.482 0.944 0.07 0.036], ...
        'String','4','BackgroundColor','w', ...
        'Tag','psth_after_s');
    hExcludeBad = uicontrol('Parent',hFig,'Style','checkbox', ...
        'Units','normalized', ...
        'Position',[0.576 0.943 0.262 0.039], ...
        'String','Exclure essais avec bad frames', ...
        'Value',1,'BackgroundColor','w', ...
        'FontSize',9,'Tag','psth_exclude_bad_trials');
    uicontrol('Parent',hFig,'Style','pushbutton', ...
        'Units','normalized', ...
        'Position',[0.846 0.944 0.118 0.037], ...
        'String','Actualiser','FontWeight','bold', ...
        'Tag','psth_refresh', ...
        'Callback',@(~,~) refresh_tuner_psth_figure(tuner_fig,hFig));

    % Espace reserve a droite : fleche -> slider -> barre de couleurs.
    % Les deux graphes conservent exactement les memes limites horizontales.
    axAvg = axes('Parent',hFig,'Units','normalized', ...
        'Position',[0.105 0.698 0.680 0.207], ...
        'Tag','ax_psth_average');
    axMap = axes('Parent',hFig,'Units','normalized', ...
        'Position',[0.105 0.123 0.680 0.512], ...
        'Tag','ax_psth_heatmap');
    hPSTHSlider = uicontrol( ...
        'Parent',hFig,'Style','slider', ...
        'Units','normalized', ...
        'Position',[0.818 0.113 0.016 0.532], ...
        'Min',0,'Max',1,'Value',1, ...
        'Enable','off', ...
        'Tag','psth_cell_slider', ...
        'TooltipString', ...
            'Naviguer parmi les cellules dans l ordre trie de la reponse evoquee', ...
        'Callback',@(src,~) psth_cell_slider_callback(tuner_fig,hFig,src));
    hInfo = uicontrol('Parent',hFig,'Style','text', ...
        'Units','normalized', ...
        'Position',[0.105 0.650 0.780 0.033], ...
        'String','', 'FontSize',9, ...
        'HorizontalAlignment','left', ...
        'BackgroundColor','w', 'Tag','psth_info');
    setappdata(hFig,'psth_axes_average',axAvg);
    setappdata(hFig,'psth_axes_map',axMap);
    setappdata(hFig,'psth_info_label',hInfo);
    setappdata(hFig,'psth_bin_control',hBin);
    setappdata(hFig,'psth_before_control',hBefore);
    setappdata(hFig,'psth_after_control',hAfter);
    setappdata(hFig,'psth_bad_control',hExcludeBad);
    setappdata(hFig,'psth_cell_slider',hPSTHSlider);
    setappdata(hFig,'psth_cell_arrow',[]);
    setappdata(hFig,'psth_slider_syncing',false);
    setappdata(hFig,'psth_refreshing',false);
    setappdata(hFig,'psth_ids_sorted',[]);
    % Repositionner le pointeur lors des redimensionnements et des zooms Y.
    set(hFig,'SizeChangedFcn', ...
        @(~,~) sync_psth_cell_navigation(tuner_fig,hFig));
    setappdata(hFig,'psth_ylim_listener', ...
        addlistener(axMap,'YLim','PostSet', ...
            @(~,~) sync_psth_cell_navigation(tuner_fig,hFig)));
    refresh_tuner_psth_figure(tuner_fig,hFig);
end

function refresh_tuner_psth_figure(tuner_fig,hFig)
    if ~ishghandle(tuner_fig) || ~isgraphics(hFig,'figure')
        return;
    end
    axAvg = getappdata(hFig,'psth_axes_average');
    axMap = getappdata(hFig,'psth_axes_map');
    hInfo = getappdata(hFig,'psth_info_label');
    if ~isgraphics(axAvg,'axes') || ~isgraphics(axMap,'axes')
        return;
    end
    % Eviter les synchronisations intermediaires durant cla/imagesc/ylim.
    setappdata(hFig,'psth_refreshing',true);
    refreshCleanup = onCleanup(@() setappdata_if_valid( ...
        hFig,'psth_refreshing',false)); %#ok<NASGU>
    bin_s = str2double(get(getappdata(hFig,'psth_bin_control'),'String'));
    before_s = str2double(get(getappdata(hFig,'psth_before_control'),'String'));
    after_s = str2double(get(getappdata(hFig,'psth_after_control'),'String'));
    if ~all(isfinite([bin_s before_s after_s])) || bin_s<=0 || ...
            before_s<=0 || after_s<=0 || bin_s>min(before_s,after_s)
        errordlg(['Parametres PSTH invalides. Choisir des durees ' ...
            'positives et un bin <= aux deux fenetres.'],'PSTH');
        return;
    end
    % Nombre entier de bins sur chaque cote : assurer que t=0 est une
    % limite de bin exacte (jamais au milieu d'un bin).
    nBefore = ceil(before_s/bin_s);
    nAfter = ceil(after_s/bin_s);
    if nBefore+nAfter>1000
        errordlg('Trop de bins : agrandir le bin ou reduire la fenetre.', ...
            'PSTH');
        return;
    end
    edges = (-nBefore:nAfter)*bin_s;
    centers = edges(1:end-1)+bin_s/2;
    preActual = nBefore*bin_s;
    postActual = nAfter*bin_s;

    DF = getappdata(tuner_fig,'DF_sg');
    raster = getappdata(tuner_fig,'Raster_saved');
    peaks = getappdata(tuner_fig,'Acttmp2_saved');
    if isempty(DF)
        errordlg('DF_sg indisponible.','PSTH');
        return;
    end
    nCellsAll = size(DF,1);
    nFrames = size(DF,2);
    fs = double(getappdata(tuner_fig,'fs_plane'));
    fsMotion = double(getappdata(tuner_fig,'fs_motion'));
    plane = double(getappdata(tuner_fig,'plane'));
    if ~isscalar(fs) || ~isfinite(fs) || fs<=0 || ...
            ~isscalar(fsMotion) || ~isfinite(fsMotion) || fsMotion<=0 || ...
            ~isscalar(plane) || ~isfinite(plane)
        errordlg('Frequence ou indice de plan invalide.','PSTH');
        return;
    end
    populationIDs = get_active_population_indices(tuner_fig,nCellsAll);
    viewerMode = getappdata(tuner_fig,'viewer_mode');
    kept = get_navigation_kept_mask(tuner_fig,nCellsAll,viewerMode);
    showRejected = getappdata(tuner_fig,'show_rejected_cells');
    if ~showRejected
        populationIDs = populationIDs(kept(populationIDs));
    end
    populationIDs = double(populationIDs(:));
    if isempty(populationIDs)
        cla(axAvg); cla(axMap);
        setappdata(hFig,'psth_ids_sorted',[]);
        text(axMap,0.5,0.5,'Aucune cellule dans la population', ...
            'Units','normalized','HorizontalAlignment','center');
        set(hInfo,'String','');
        setappdata(hFig,'psth_refreshing',false);
        sync_psth_cell_navigation(tuner_fig,hFig);
        return;
    end
    if isempty(raster) && ~iscell(peaks)
        errordlg('Aucun raster de pics disponible.','PSTH');
        return;
    end

    planeStart = (plane-1)/fsMotion;
    planeEnd = planeStart+(nFrames-1)/fs;
    stim_segs = double(getappdata(tuner_fig,'stim_segs_time'));
    stimTimesAll = stim_segs(:,1);
    stimTimesAll = unique(stimTimesAll(isfinite(stimTimesAll)),'stable');
    % Ne garder que les stimulations dont la fenetre complete se trouve
    % dans l'enregistrement du plan courant.
    validTrials = stimTimesAll-preActual >= planeStart-1e-8 & ...
        stimTimesAll+postActual <= planeEnd+1e-8;
    badSegs = getappdata(tuner_fig,'bad_segs_time');
    badOmitted = 0;
    if get(getappdata(hFig,'psth_bad_control'),'Value') && ~isempty(badSegs)
        for j=find(validTrials(:)).'
            t0 = stimTimesAll(j);
            overlaps = badSegs(:,1)<(t0+postActual) & ...
                badSegs(:,2)>(t0-preActual);
            if any(overlaps)
                validTrials(j) = false;
                badOmitted = badOmitted+1;
            end
        end
    end
    stimTimes = stimTimesAll(validTrials);
    nTrials = numel(stimTimes);
    if nTrials==0
        cla(axAvg); cla(axMap);
        setappdata(hFig,'psth_ids_sorted',[]);
        text(axMap,0.5,0.5, ...
            'Aucun essai complet. Reduire la fenetre ou desactiver le filtre bad frames.', ...
            'Units','normalized','HorizontalAlignment','center', ...
            'FontSize',11);
        set(hInfo,'String',sprintf('%d stimulation(s) detectee(s), aucune exploitable.', ...
            numel(stimTimesAll)));
        setappdata(hFig,'psth_refreshing',false);
        sync_psth_cell_navigation(tuner_fig,hFig);
        return;
    end

    % La conversion frame -> temps reproduit exactement celle des axes du
    % tuner (offset du plan dans le referentiel fs_motion global).
    nCells = numel(populationIDs);
    counts = zeros(nCells,numel(centers));
    rasterOK = (isnumeric(raster) || islogical(raster)) && ...
        size(raster,1)>=max(populationIDs) && size(raster,2)>=nFrames;
    for i=1:nCells
        cid = populationIDs(i);
        if rasterOK
            frameIDs = find(raster(cid,1:min(nFrames,size(raster,2))));
        elseif iscell(peaks) && cid<=numel(peaks)
            frameIDs = double(peaks{cid}(:));
        else
            frameIDs = [];
        end
        if isempty(frameIDs)
            continue;
        end
        frameIDs = double(frameIDs(:));
        frameIDs = frameIDs(isfinite(frameIDs) & ...
            frameIDs>=1 & frameIDs<=nFrames);
        if isempty(frameIDs)
            continue;
        end
        eventTimes = planeStart+(frameIDs-1)/fs;
        for j=1:nTrials
            stimT = stimTimes(j);
            idx = eventTimes >= stimT-preActual & ...
                eventTimes <= stimT+postActual;
            if any(idx)
                counts(i,:) = counts(i,:) + ...
                    histcounts(eventTimes(idx)-stimT,edges);
            end
        end
    end

    % Reponse evoquee = variation du TAUX de pics post/pre-stimulation.
    % Comparaison sur deux fenetres de meme duree (jusqu'a 2 secondes).
    responseDuration = min([2,preActual,postActual]);
    ixPre = centers>=-responseDuration-1e-8 & centers<0;
    ixPost = centers>=0 & centers<responseDuration-1e-8;
    if ~any(ixPre) || ~any(ixPost)
        errordlg('Pas assez de bins pour calculer la reponse evoquee.', ...
            'PSTH');
        return;
    end
    ratePre = sum(counts(:,ixPre),2) / (nTrials*sum(ixPre)*bin_s);
    ratePost = sum(counts(:,ixPost),2) / (nTrials*sum(ixPost)*bin_s);
    evoked = ratePost-ratePre;
    [~,sortIdx] = sortrows([-evoked,-ratePost,populationIDs],[1 2 3]);
    sortedIDs = populationIDs(sortIdx);
    sortedCounts = counts(sortIdx,:);
    meanCounts = mean(counts,1);
    setappdata(hFig,'psth_ids_sorted',sortedIDs);
    setappdata(hFig,'psth_time_edges',edges);

    cla(axAvg);
    cla(axMap);
    plot(axAvg,centers,meanCounts,'-','LineWidth',2.2, ...
        'Color',[0.12 0.40 0.30]);
    hold(axAvg,'on');
    xline(axAvg,0,'--','Color',[0.03 0.50 0.72], ...
        'LineWidth',1.5);
    hold(axAvg,'off');
    box(axAvg,'off');
    ylabel(axAvg,{'Pics / bin','(moy. cellules)'},'FontSize',11);
    title(axAvg,sprintf('Activite moyenne (%d cellules, %d stimulations)', ...
        nCells,nTrials),'FontWeight','bold','FontSize',12);
    set(axAvg,'XTickLabel',[],'FontSize',10);
    ylim(axAvg,[0 max(0.1,1.12*max(meanCounts))]);

    imagesc(axMap,[centers(1) centers(end)],[1 nCells],sortedCounts);
    set(axMap,'YDir','reverse','FontSize',10);
    colormap(axMap,hot(256));
    caxis(axMap,[0 max(1,max(sortedCounts(:)))]);
    box(axMap,'on');
    hold(axMap,'on');
    xline(axMap,0,'--','Color',[0.03 0.65 0.85], ...
        'LineWidth',1.5);
    hold(axMap,'off');
    ylim(axMap,[0.5 nCells+0.5]);
    yTicks = unique(round(linspace(1,nCells,min(10,nCells))));
    set(axMap,'YTick',yTicks, ...
        'YTickLabel',cellstr(num2str(sortedIDs(yTicks))));
    xlabel(axMap,'Temps par rapport au debut de stimulation (s)', ...
        'FontSize',11);
    ylabel(axMap,'ID Combined (tri reponse evoquee)','FontSize',11);
    title(axMap,'Nombre de pics par bin et par cellule (somme des essais)', ...
        'FontSize',12);
    hCB = colorbar(axMap,'eastoutside');
    ylabel(hCB,'Nombre de pics / bin','FontSize',10);
    % Placer explicitement la colorbar A DROITE du curseur PSTH.
    % Eviter que colorbar() ne retrecisse l'axe et ne deplace la fleche.
    set(axMap,'Units','normalized', ...
        'Position',[0.105 0.123 0.680 0.512]);
    set(axAvg,'Units','normalized', ...
        'Position',[0.105 0.698 0.680 0.207]);
    set(hCB,'Units','normalized', ...
        'Position',[0.890 0.123 0.017 0.512]);
    setappdata(hFig,'psth_colorbar',hCB);
    linkaxes([axAvg axMap],'x');
    xlim(axMap,[-preActual postActual]);

    selectedName = char(string(getappdata(tuner_fig,'selected_signal')));
    set(hInfo,'String',sprintf( ...
        ['Tri : taux post (0-%.1f s) - taux pre (-%.1f-0 s) | ' ...
         'Population : %s | %d / %d essais (bad frames : %d exclus)'], ...
        responseDuration,responseDuration,selectedName, ...
        nTrials,numel(stimTimesAll),badOmitted));
    setappdata(hFig,'psth_refreshing',false);
    update_psth_current_cell_highlight(tuner_fig);
end

function update_psth_current_cell_highlight(tuner_fig)
    % Appelee depuis le tuner a chaque changement de cellule.
    % Ne re-trie ni ne recalcule les donnees du PSTH.
    if isempty(tuner_fig) || ~ishghandle(tuner_fig) || ...
            ~isappdata(tuner_fig,'psth_figure')
        return;
    end
    hFig = getappdata(tuner_fig,'psth_figure');
    sync_psth_cell_navigation(tuner_fig,hFig);
end

function sync_psth_cell_navigation(tuner_fig,hFig)
    % Meme ergonomie que le raster principal : fleche noire a gauche
    % d'un curseur vertical, le tout avant la colorbar, sans aucune ligne
    % horizontale superposee aux bins de la carte d'activite.
    if isempty(tuner_fig) || ~ishghandle(tuner_fig) || ...
            isempty(hFig) || ~isgraphics(hFig,'figure') || ...
            ~isappdata(hFig,'psth_cell_slider') || ...
            (isappdata(hFig,'psth_refreshing') && ...
             getappdata(hFig,'psth_refreshing')) || ...
            (isappdata(hFig,'psth_slider_syncing') && ...
             getappdata(hFig,'psth_slider_syncing'))
        return;
    end
    axMap = getappdata(hFig,'psth_axes_map');
    hSlider = getappdata(hFig,'psth_cell_slider');
    if isempty(axMap) || ~isgraphics(axMap,'axes') || ...
            isempty(hSlider) || ~isgraphics(hSlider,'uicontrol')
        return;
    end
    hArrow = getappdata(hFig,'psth_cell_arrow');

    % Geometrie dans le referentiel de la figure PSTH, actualisee au zoom
    % et a chaque redimensionnement (Windows / MATLAB).
    axPix = getpixelposition(axMap,true);
    figPix = getpixelposition(hFig);
    if numel(axPix)==4 && numel(figPix)==4 && ...
            all(isfinite([axPix figPix])) && ...
            axPix(3)>0 && axPix(4)>0 && figPix(3)>0 && figPix(4)>0
        sliderW = max(12,round(0.012*figPix(3)));
        sliderX = axPix(1)+axPix(3)+max(32,round(0.029*figPix(3)));
        % Limite droite strictement avant la barre de couleurs.
        sliderX = min(sliderX,0.890*figPix(3)-sliderW-12);
        margin = min(axPix(2),figPix(4)-axPix(2)-axPix(4));
        endcap = max(0,min(round(0.010*figPix(4)),floor(margin-2)));
        set(hSlider,'Units','pixels','Position',[ ...
            round(sliderX),round(axPix(2)-endcap), ...
            sliderW,round(axPix(4)+2*endcap)]);
    end

    ids = round(double(getappdata(hFig,'psth_ids_sorted')));
    ids = ids(:);
    n = numel(ids);
    yl = ylim(axMap);
    firstVisible = max(1,ceil(yl(1)));
    lastVisible = min(n,floor(yl(2)));
    if n==0 || any(~isfinite(yl)) || diff(yl)<=0 || ...
            firstVisible>lastVisible
        set(hSlider,'Visible','off','Enable','off');
        if ~isempty(hArrow) && isgraphics(hArrow)
            set(hArrow,'Visible','off');
        end
        return;
    end

    row = [];
    if isappdata(tuner_fig,'cell_id')
        cid = getappdata(tuner_fig,'cell_id');
        if isnumeric(cid) && isscalar(cid) && isfinite(cid)
            row = find(ids==round(cid),1,'first');
        end
    end
    rowForSlider = row;
    if isempty(rowForSlider) || rowForSlider<firstVisible || ...
            rowForSlider>lastVisible
        rowForSlider = firstVisible;
    end

    % Au dezoom complet, respecter l'orientation du slider native :
    % premiere cellule en haut lorsque l'axe Y est inverse.
    setappdata(hFig,'psth_slider_syncing',true);
    syncCleanup = onCleanup(@() setappdata_if_valid( ...
        hFig,'psth_slider_syncing',false)); %#ok<NASGU>
    fullView = n>1 && ...
        all(abs(yl-[0.5 n+0.5])<1e-6*max(1,n));
    if n==1
        set(hSlider,'Visible','on','Enable','off', ...
            'Min',0,'Max',1,'Value',1,'SliderStep',[1 1]);
    elseif fullView
        if strcmp(get(axMap,'YDir'),'reverse')
            sliderValue = n-rowForSlider+1;
        else
            sliderValue = rowForSlider;
        end
        smallStep = 1/(n-1);
        largeStep = min(1,max(smallStep,5/(n-1)));
        set(hSlider,'Visible','on','Enable','on', ...
            'Min',1,'Max',n,'Value',sliderValue, ...
            'SliderStep',[smallStep largeStep]);
    else
        span = diff(yl);
        if strcmp(get(axMap,'YDir'),'reverse')
            sliderValue = yl(2)-rowForSlider;
        else
            sliderValue = rowForSlider-yl(1);
        end
        sliderValue = max(0,min(span,sliderValue));
        set(hSlider,'Visible','on','Enable','on', ...
            'Min',0,'Max',span,'Value',sliderValue, ...
            'SliderStep',[min(1,1/span) min(1,5/span)]);
    end

    if isempty(row) || row<yl(1) || row>yl(2)
        if ~isempty(hArrow) && isgraphics(hArrow)
            set(hArrow,'Visible','off');
        end
        return;
    end
    % Positionner la pointe au centre exact de la ligne de cellule.
    frac = (row-yl(1))/diff(yl);
    if strcmp(get(axMap,'YDir'),'reverse')
        frac = 1-frac;
    end
    frac = max(0,min(1,frac));
    rowY = axPix(2)+axPix(4)*frac;
    sliderPix = getpixelposition(hSlider,false);
    xArrow = round(axPix(1)+axPix(3)+1);
    arrowW = max(14,min(28,sliderPix(1)-xArrow-2));
    arrowH = max(18,round(0.030*figPix(4)));
    yArrow = round(rowY-arrowH/2-3);
    yArrow = max(round(axPix(2)), ...
        min(round(axPix(2)+axPix(4)-arrowH),yArrow));
    if isempty(hArrow) || ~isgraphics(hArrow,'uicontrol')
        if ~isempty(hArrow) && isgraphics(hArrow)
            delete(hArrow);
        end
        hArrow = uicontrol( ...
            'Parent',hFig,'Style','text','Units','pixels', ...
            'String',char(8592), ...
            'FontSize',16,'FontWeight','bold', ...
            'ForegroundColor',[0 0 0], ...
            'BackgroundColor','w', ...
            'HorizontalAlignment','center', ...
            'Enable','inactive','HitTest','off', ...
            'Tag','psth_current_cell_arrow');
        setappdata(hFig,'psth_cell_arrow',hArrow);
    end
    set(hArrow,'Units','pixels', ...
        'Position',[xArrow yArrow arrowW arrowH], ...
        'String',char(8592),'Visible','on');
    try
        uistack(hArrow,'top');
    catch
    end
end

function psth_cell_slider_callback(tuner_fig,hFig,hSlider)
    % Le curseur est interactif : clic / glissement = navigation dans le
    % tuner principal, en utilisant toujours les IDs Combined originaux.
    if isempty(tuner_fig) || ~ishghandle(tuner_fig) || ...
            isempty(hFig) || ~isgraphics(hFig,'figure') || ...
            isempty(hSlider) || ~isgraphics(hSlider,'uicontrol') || ...
            (isappdata(hFig,'psth_slider_syncing') && ...
             getappdata(hFig,'psth_slider_syncing'))
        return;
    end
    axMap = getappdata(hFig,'psth_axes_map');
    if isempty(axMap) || ~isgraphics(axMap,'axes')
        return;
    end
    ids = round(double(getappdata(hFig,'psth_ids_sorted')));
    ids = ids(:);
    n = numel(ids);
    if n==0
        return;
    end
    yl = ylim(axMap);
    firstVisible = max(1,ceil(yl(1)));
    lastVisible = min(n,floor(yl(2)));
    if firstVisible>lastVisible
        return;
    end
    sliderValue = double(get(hSlider,'Value'));
    fullView = n>1 && ...
        all(abs(yl-[0.5 n+0.5])<1e-6*max(1,n));
    if n==1
        row = 1;
    elseif fullView
        if strcmp(get(axMap,'YDir'),'reverse')
            row = n-round(sliderValue)+1;
        else
            row = round(sliderValue);
        end
    elseif strcmp(get(axMap,'YDir'),'reverse')
        row = round(yl(2)-sliderValue);
    else
        row = round(yl(1)+sliderValue);
    end
    row = max(firstVisible,min(lastVisible,row));
    select_combined_cell_in_tuner(tuner_fig,ids(row));
    update_psth_current_cell_highlight(tuner_fig);
end

function close_tuner_psth_figure(tuner_fig,hFig)
    if ~isempty(tuner_fig) && ishghandle(tuner_fig) && ...
            isappdata(tuner_fig,'psth_figure') && ...
            isequal(getappdata(tuner_fig,'psth_figure'),hFig)
        setappdata(tuner_fig,'psth_figure',[]);
    end
    if ~isempty(hFig) && isgraphics(hFig,'figure')
        delete(hFig);
    end
end

function run_tuner_measure_from_button(fig,hButton,measure_name)
    if isempty(fig) || ~ishghandle(fig)
        return;
    end
    if nargin < 3 || isempty(measure_name)
        return;
    end
    measure_name = lower(strtrim(char(string(measure_name))));
    if ~ismember(measure_name, ...
            {'frequency','bursts','pairwise','states','motion_modulation','sce','clusters'})
        return;
    end
    if ~isappdata(fig,'metrics_context')
        errordlg('Contexte métriques indisponible.','Calcul mesure');
        return;
    end
    context = getappdata(fig,'metrics_context');
    if ~isstruct(context) || isempty(fieldnames(context))
        errordlg('Contexte métriques indisponible.','Calcul mesure');
        return;
    end

    switch measure_name
        case 'bursts'
            required_functions = {'compute_cascade_burst_rates'};
        case 'frequency'
            required_functions = {'compute_tuner_frequency_metrics'};
        case 'pairwise'
            required_functions = {'compute_tuner_pairwise_correlations'};
        case 'states'
            required_functions = {'compute_tuner_state_metrics'};
        case 'motion_modulation'
            required_functions = {'compute_tuner_motion_modulation_metrics'};
        case 'sce'
            required_functions = {'compute_tuner_sce_metrics'};
        case 'clusters'
            required_functions = { ...
                'compute_tuner_clusters_metrics', ...
                'kmeansopttest', ...
                'kmeansoptrnd'};
    end
    for iRequired = 1:numel(required_functions)
        required_function = required_functions{iRequired};
        if exist(required_function,'file') ~= 2
            errordlg(sprintf('%s.m est introuvable.',required_function), ...
                'Calcul mesure');
            return;
        end
    end

    old_string = '';
    if nargin >= 2 && ~isempty(hButton) && ishghandle(hButton)
        old_string = get(hButton,'String');
        set(hButton,'String','Calcul...','Enable','off');
    end
    drawnow;

    try
        plane_index = round(double(getappdata(fig,'plane')));
        include_stims_metrics = logical(getappdata(fig,'include_stims'));
        first_stim_metrics = getappdata(fig,'first_stim_frame_global');

        % Le crop pre-stimulation s'applique a TOUTES les metriques,
        % y compris States et SCEs et quel que soit le mode (Viewer/Process).
        % Ainsi, lorsque include_stims == false, les donnees sont tronquees
        % AVANT le calcul puis la figure complementaire n'affiche jamais la
        % partie post-stimulation comme si elle avait ete analysee.

        [data_metrics,nKeepPlane] = ...
            build_current_plan_metrics_data( ...
                fig, ...
                context, ...
                include_stims_metrics, ...
                first_stim_metrics);

        sampling_rate = double(context.sampling_rate);
        include_electroporated_cells = ...
            char(string(context.include_electroporated_cells));
        state_options = struct();
        if isfield(context,'state_options') && isstruct(context.state_options)
            state_options = context.state_options;
        elseif isfield(context,'burst_options') && isstruct(context.burst_options)
            % Compatibilite : compute_tuner_state_metrics ignore les anciens
            % parametres d'enveloppe/burst et conserve les champs utiles.
            state_options = context.burst_options;
        end

        activity = struct();
        network = struct();
        switch measure_name
            case 'bursts'
                [raster,bad,ids] = get_current_plan_sce_inputs( ...
                    data_metrics,plane_index,getappdata(fig,'cell_type'));
                opts = getappdata(fig,'opts');
                counts = opts.cascade_counts(ids,1:size(raster,2));
                activity.source_cell_ids = ids;
                activity.counts = counts;
                activity.bad_frames = bad;
                [activity.rates,activity.burst_frames] = compute_cascade_burst_rates( ...
                    counts,bad,getappdata(fig,'fs_plane'));
                setappdata(fig,'last_burst_metrics',activity);

            case 'frequency'
                activity = compute_tuner_frequency_metrics( ...
                    data_metrics, ...
                    1, ...
                    sampling_rate, ...
                    include_electroporated_cells, ...
                    plane_index);
                setappdata(fig,'last_frequency_metrics',activity);

            case 'pairwise'
                [DF_gcamp_network,DF_mtor_network,bad_frame_mask_network] = ...
                    get_current_plan_network_inputs( ...
                        data_metrics, ...
                        plane_index);
                network = compute_tuner_pairwise_correlations( ...
                    DF_gcamp_network, ...
                    DF_mtor_network, ...
                    bad_frame_mask_network);
                setappdata(fig,'last_network_metrics',network);

            case 'states'
                activity = compute_tuner_state_metrics( ...
                    data_metrics, ...
                    1, ...
                    sampling_rate, ...
                    include_electroporated_cells, ...
                    state_options, ...
                    plane_index);
                setappdata(fig,'last_state_metrics',activity);

            case 'motion_modulation'
                activity = compute_tuner_motion_modulation_metrics( ...
                    data_metrics, ...
                    1, ...
                    sampling_rate, ...
                    include_electroporated_cells, ...
                    plane_index);
                setappdata(fig,'last_motion_modulation_metrics',activity);

            case 'sce'
                [Raster_sce,bad_frame_mask_sce,sce_source_cell_ids] = ...
                    get_current_plan_sce_inputs( ...
                        data_metrics, ...
                        plane_index, ...
                        getappdata(fig,'cell_type'));
                synchronous_frames_sce = ...
                    double(getappdata(fig,'synchronous_frames'));
                [sce_frequency_per_cell_per_min,sce_view] = ...
                    compute_tuner_sce_metrics( ...
                        Raster_sce, ...
                        sampling_rate, ...
                        synchronous_frames_sce, ...
                        bad_frame_mask_sce);
                sce_view.source_cell_ids = sce_source_cell_ids(:);
                activity = struct( ...
                    'sce_frequency_per_cell_per_min', ...
                    sce_frequency_per_cell_per_min, ...
                    'sce_view',sce_view);
                setappdata(fig,'last_sce_metrics',activity);

            case 'clusters'
                % Detection d'assemblees propre au clustering. Contrairement
                % au bouton SCEs, on NE reutilise PAS compute_tuner_sce_metrics :
                % le detecteur est volontairement plus sensible a de petites
                % assemblees et autorise une tolerance temporelle de quelques
                % secondes entre les cellules participantes.
                [Raster_cluster,bad_frame_mask_cluster,cluster_source_cell_ids] = ...
                    get_current_plan_sce_inputs( ...
                        data_metrics, ...
                        plane_index, ...
                        getappdata(fig,'cell_type'));

                cluster_options = struct();
                if isfield(context,'cluster_options') && ...
                        isstruct(context.cluster_options)
                    cluster_options = context.cluster_options;
                end

                cluster_metrics = compute_tuner_clusters_metrics( ...
                    Raster_cluster, ...
                    sampling_rate, ...
                    bad_frame_mask_cluster, ...
                    cluster_source_cell_ids(:), ...
                    cluster_options);

                activity = struct( ...
                    'cluster_metrics',cluster_metrics);
                setappdata(fig,'last_cluster_metrics',activity);
        end

        show_tuner_metrics_figure( ...
            fig, ...
            measure_name, ...
            activity, ...
            network, ...
            data_metrics, ...
            sampling_rate, ...
            plane_index);

        if ~isempty(hButton) && ishghandle(hButton)
            set(hButton,'String',old_string,'Enable','on');
        end

        fprintf('\n[Mesure tuner] %s terminé | %s | %s | plan %d', ...
            measure_name, ...
            char(string(getappdata(fig,'animal'))), ...
            char(string(getappdata(fig,'date'))), ...
            plane_index-1);
        if ~include_stims_metrics && ~isempty(nKeepPlane)
            fprintf(' | %d frames avant stimulation',nKeepPlane);
        end
        fprintf('.\n');

    catch ME
        if ~isempty(hButton) && ishghandle(hButton)
            set(hButton,'String',old_string,'Enable','on');
        end
        fprintf(2,'\nERREUR calcul mesure depuis le tuner\n');
        fprintf(2,'%s\n',getReport(ME,'extended','hyperlinks','off'));
        errordlg(sprintf('Calcul mesure impossible :\n%s',ME.message), ...
            'Calcul mesure');
    end
end

function [data_out,nKeepPlane,selection_info] = ...
    build_current_plan_metrics_data( ...
        fig,context,include_stims,first_stim_frame_global)

    plane_index = round(double(getappdata(fig,'plane')));
    nPlanes = max(1,round(double(context.nPlanes)));
    if plane_index < 1 || plane_index > nPlanes
        error('Indice du plan courant invalide.');
    end

    DF = double(getappdata(fig,'DF_sg'));
    noise_est = getappdata(fig,'noise_est');
    Raster = getappdata(fig,'Raster_saved');
    thresholds = getappdata(fig,'thresholds_saved');
    cell_type = lower(strtrim(char(string(getappdata(fig,'cell_type')))));
    effective_status = get_effective_cell_status(fig);
    valid_cells = find(effective_status(:)==+1);
    current_cell_id = round(double(getappdata(fig,'cell_id')));
    selection_info = struct( ...
        'cell_id', current_cell_id, ...
        'population', '', ...
        'local_index', [], ...
        'combined_index', [], ...
        'is_combined', strcmp(cell_type,'combined'), ...
        'included', false);

    if isempty(DF) || isempty(Raster)
        error('DF ou Raster du plan courant vide.');
    end

    nCells = min(size(DF,1),size(Raster,1));
    nFrames = min(size(DF,2),size(Raster,2));
    DF = DF(1:nCells,1:nFrames);
    Raster = Raster(1:nCells,1:nFrames);
    thresholds = normalize_metrics_vector(thresholds,nCells);
    noise_est = normalize_metrics_vector(noise_est,nCells);
    valid_cells = unique(round(double(valid_cells(:))),'stable');
    valid_cells = valid_cells(valid_cells>=1 & valid_cells<=nCells);

    data_out = struct();
    data_out.motion = struct();
    bad_segs_planes = cell(1,nPlanes);
    if isappdata(fig,'bad_segs')
        bad_segs_planes{plane_index} = getappdata(fig,'bad_segs');
    end
    data_out.motion.bad_segs_group = {bad_segs_planes};
    if isappdata(fig,'speed_active')
        data_out.motion.speed_active_group = {getappdata(fig,'speed_active')};
    else
        data_out.motion.speed_active_group = {[]};
    end

    process_electroporated = strcmp( ...
        char(string(context.include_electroporated_cells)),'1');

    switch cell_type
        case 'combined'
            electroporated = [];
            if isappdata(fig,'electroporated_indices')
                electroporated = getappdata(fig,'electroporated_indices');
            end
            electroporated = unique(round(double(electroporated(:))),'stable');
            electroporated = electroporated( ...
                electroporated>=1 & electroporated<=nCells);
            all_cells = (1:nCells).';
            gcamp_cells = setdiff(all_cells,electroporated,'stable');
            kept_gcamp = valid_cells(ismember(valid_cells,gcamp_cells));
            kept_mtor = valid_cells(ismember(valid_cells,electroporated));
            if ismember(current_cell_id,electroporated)
                selection_info.population = 'electroporated';
                selection_info.local_index = find(kept_mtor==current_cell_id,1);
                if ~isempty(selection_info.local_index)
                    selection_info.combined_index = ...
                        numel(kept_gcamp) + selection_info.local_index;
                end
            else
                selection_info.population = 'gcamp';
                selection_info.local_index = find(kept_gcamp==current_cell_id,1);
                selection_info.combined_index = selection_info.local_index;
            end
            selection_info.included = ~isempty(selection_info.local_index);
            data_out = set_metrics_branch_at_plane( ...
                data_out,'gcamp',plane_index,nPlanes, ...
                DF,Raster,thresholds,noise_est,kept_gcamp);
            if process_electroporated
                data_out = set_metrics_branch_at_plane( ...
                    data_out,'electroporated',plane_index,nPlanes, ...
                    DF,Raster,thresholds,noise_est,kept_mtor);
            end

        case 'gcamp'
            selection_info.population = 'gcamp';
            selection_info.local_index = find(valid_cells==current_cell_id,1);
            selection_info.included = ~isempty(selection_info.local_index);
            data_out = set_metrics_branch_at_plane( ...
                data_out,'gcamp',plane_index,nPlanes, ...
                DF,Raster,thresholds,noise_est,valid_cells);
            if process_electroporated
                data_out = set_metrics_branch_at_plane( ...
                    data_out,'electroporated',plane_index,nPlanes, ...
                    DF,Raster,thresholds,noise_est,[]);
            end

        otherwise
            error(['Le calcul depuis le tuner nécessite un signal GCaMP ' ...
                'ou combined. Type courant : %s'],cell_type);
    end

    nKeepPlane = [];
    if ~include_stims && ~isempty(first_stim_frame_global) && ...
            isfinite(double(first_stim_frame_global(1)))
        nKeepPlane = compute_metrics_frames_before_first_stim( ...
            double(first_stim_frame_global(1)),plane_index,nPlanes);
        data_out = crop_metrics_current_plan( ...
            data_out,plane_index,nKeepPlane,first_stim_frame_global);
    end
end

function data = set_metrics_branch_at_plane( ...
        data,name,p,nPlanes,DF,Raster,thresholds,noise_est,rows)
    branch = [name '_plane'];
    rows = unique(round(double(rows(:))),'stable');
    rows = rows(rows>=1 & rows<=size(DF,1));

    DF_planes = cell(1,nPlanes);
    Raster_planes = cell(1,nPlanes);
    threshold_planes = cell(1,nPlanes);
    noise_planes = cell(1,nPlanes);
    source_id_planes = cell(1,nPlanes);

    DF_planes{p} = DF(rows,:);
    Raster_planes{p} = Raster(rows,:);
    threshold_planes{p} = thresholds(rows);
    noise_planes{p} = noise_est(rows);
    source_id_planes{p} = rows(:);

    data.(branch) = struct();
    data.(branch).(['DF_' name '_by_plane']) = {DF_planes};
    data.(branch).(['Raster_' name '_by_plane']) = {Raster_planes};
    data.(branch).(['thresholds_' name '_by_plane']) = {threshold_planes};
    data.(branch).(['noise_est_' name '_by_plane']) = {noise_planes};
    data.(branch).source_cell_ids_by_plane = {source_id_planes};
end

function x = normalize_metrics_vector(x,n)
    if isempty(x)
        x = nan(n,1);
        return;
    end
    x = double(x(:));
    if numel(x) < n
        x(end+1:n,1) = NaN;
    elseif numel(x) > n
        x = x(1:n);
    end
end

function nKeep = compute_metrics_frames_before_first_stim(S,p,nPlanes)
    S = round(double(S));
    p = round(double(p));
    nPlanes = max(1,round(double(nPlanes)));
    nKeep = floor((S-1-p)/nPlanes)+1;
    nKeep = max(0,nKeep);
end

function data = crop_metrics_current_plan( ...
        data,p,nKeepPlane,first_stim_frame_global)
    branches = {'gcamp','electroporated'};
    for b = 1:numel(branches)
        name = branches{b};
        branch = [name '_plane'];
        if ~isfield(data,branch) || ~isstruct(data.(branch))
            continue;
        end
        fields = {['DF_' name '_by_plane'],['Raster_' name '_by_plane']};
        for f = 1:numel(fields)
            fn = fields{f};
            if ~isfield(data.(branch),fn) || ...
                    isempty(data.(branch).(fn)) || ...
                    isempty(data.(branch).(fn){1}) || ...
                    numel(data.(branch).(fn){1}) < p || ...
                    isempty(data.(branch).(fn){1}{p})
                continue;
            end
            X = data.(branch).(fn){1}{p};
            nk = min(size(X,2),nKeepPlane);
            data.(branch).(fn){1}{p} = X(:,1:nk);
        end
    end

    if ~isfield(data,'motion') || ~isstruct(data.motion)
        return;
    end
    nKeepGlobal = max(0,round(double(first_stim_frame_global(1)))-1);
    global_fields = {'motion_energy_group','speed_active_group'};
    for k = 1:numel(global_fields)
        fn = global_fields{k};
        if ~isfield(data.motion,fn) || ~iscell(data.motion.(fn)) || ...
                isempty(data.motion.(fn))
            continue;
        end
        value = data.motion.(fn){1};
        while iscell(value) && numel(value)==1
            value = value{1};
        end
        if isnumeric(value) || islogical(value)
            value = value(:);
            value = value(1:min(numel(value),nKeepGlobal));
            data.motion.(fn) = {value};
        end
    end
end

function [DF_gcamp,DF_mtor,bad_frame_mask] = ...
    get_current_plan_network_inputs(data,p)
    DF_gcamp = get_metrics_plane_matrix( ...
        data,'gcamp_plane','DF_gcamp_by_plane',p);
    DF_mtor = get_metrics_plane_matrix( ...
        data,'electroporated_plane','DF_electroporated_by_plane',p);
    nFrames = 0;
    if ~isempty(DF_gcamp)
        nFrames = size(DF_gcamp,2);
    elseif ~isempty(DF_mtor)
        nFrames = size(DF_mtor,2);
    end
    bad_frame_mask = false(1,nFrames);
    if nFrames == 0 || ~isfield(data,'motion') || ...
            ~isstruct(data.motion) || ...
            ~isfield(data.motion,'bad_segs_group') || ...
            ~iscell(data.motion.bad_segs_group) || ...
            isempty(data.motion.bad_segs_group)
        return;
    end
    bad_segs_by_plane = data.motion.bad_segs_group{1};
    if iscell(bad_segs_by_plane)
        if numel(bad_segs_by_plane) < p
            return;
        end
        bad_segs = bad_segs_by_plane{p};
    else
        if p ~= 1
            return;
        end
        bad_segs = bad_segs_by_plane;
    end
    bad_frame_mask = metrics_bad_segs_to_mask(bad_segs,nFrames);
end

function [Raster,bad_frame_mask,source_cell_ids] = ...
    get_current_plan_sce_inputs(data,p,cell_type)
    Raster = [];
    bad_frame_mask = [];
    source_cell_ids = zeros(0,1);
    cell_type = lower(strtrim(char(string(cell_type))));

    Raster_gcamp = get_metrics_plane_matrix( ...
        data,'gcamp_plane','Raster_gcamp_by_plane',p);
    Raster_mtor = get_metrics_plane_matrix( ...
        data,'electroporated_plane','Raster_electroporated_by_plane',p);
    source_gcamp = get_metrics_plane_matrix( ...
        data,'gcamp_plane','source_cell_ids_by_plane',p);
    source_mtor = get_metrics_plane_matrix( ...
        data,'electroporated_plane','source_cell_ids_by_plane',p);
    source_gcamp = double(source_gcamp(:));
    source_mtor = double(source_mtor(:));

    if strcmp(cell_type,'combined')
        if isempty(Raster_gcamp)
            Raster = Raster_mtor;
            source_cell_ids = source_mtor;
        elseif isempty(Raster_mtor)
            Raster = Raster_gcamp;
            source_cell_ids = source_gcamp;
        else
            nFrames = min(size(Raster_gcamp,2),size(Raster_mtor,2));
            Raster = [ ...
                Raster_gcamp(:,1:nFrames); ...
                Raster_mtor(:,1:nFrames)];
            source_cell_ids = [source_gcamp;source_mtor];
        end
    elseif contains(cell_type,'electroporated') || strcmp(cell_type,'mtor')
        Raster = Raster_mtor;
        source_cell_ids = source_mtor;
    else
        Raster = Raster_gcamp;
        source_cell_ids = source_gcamp;
    end

    if isempty(Raster)
        return;
    end
    Raster = Raster ~= 0;
    if numel(source_cell_ids) ~= size(Raster,1)
        source_cell_ids = (1:size(Raster,1)).';
    end
    nFrames = size(Raster,2);
    bad_frame_mask = false(1,nFrames);
    if ~isfield(data,'motion') || ~isstruct(data.motion) || ...
            ~isfield(data.motion,'bad_segs_group') || ...
            ~iscell(data.motion.bad_segs_group) || ...
            isempty(data.motion.bad_segs_group)
        return;
    end
    bad_segs_by_plane = data.motion.bad_segs_group{1};
    if iscell(bad_segs_by_plane)
        if numel(bad_segs_by_plane) < p
            return;
        end
        bad_segs = bad_segs_by_plane{p};
    else
        if p ~= 1
            return;
        end
        bad_segs = bad_segs_by_plane;
    end
    bad_frame_mask = metrics_bad_segs_to_mask(bad_segs,nFrames);
end

function X = get_metrics_plane_matrix(data,branch,field,p)
    X = [];
    if ~isfield(data,branch) || ~isstruct(data.(branch)) || ...
            ~isfield(data.(branch),field) || ...
            ~iscell(data.(branch).(field)) || ...
            isempty(data.(branch).(field)) || ...
            ~iscell(data.(branch).(field){1}) || ...
            numel(data.(branch).(field){1}) < p
        return;
    end
    X = data.(branch).(field){1}{p};
end

function bad = metrics_bad_segs_to_mask(bad_segs,nFrames)
    bad = false(1,nFrames);
    if isempty(bad_segs) || ~isnumeric(bad_segs) || nFrames <= 0
        return;
    end
    bad_segs = double(bad_segs);
    if isvector(bad_segs) && numel(bad_segs) == 2
        bad_segs = reshape(bad_segs,1,2);
    end
    if size(bad_segs,2) < 2
        return;
    end
    for k = 1:size(bad_segs,1)
        a = bad_segs(k,1);
        b = bad_segs(k,2);
        if ~isfinite(a) || ~isfinite(b)
            continue;
        end
        a = round(a);
        b = round(b);
        if a > b
            tmp = a; a = b; b = tmp;
        end
        a = max(1,a);
        b = min(nFrames,b);
        if a <= b
            bad(a:b) = true;
        end
    end
end

function set_secondary_figure_always_on_top(hFig,tf)
    % Garder une figure secondaire au-dessus du tuner SANS la rendre modale.
    % MATLAB ne fournit pas de propriete publique AlwaysOnTop pour les
    % figures classiques. Sur MATLAB Desktop/Windows, la fenetre native est
    % donc configuree via JavaFrame. Si Java n'est pas disponible, la
    % fonction echoue silencieusement sans modifier le comportement GUI.
    if nargin < 2
        tf = true;
    end
    if isempty(hFig) || ~isgraphics(hFig,'figure')
        return;
    end
    drawnow;
    warning_state = [];
    cleanup_warning = [];
    try
        warning_state = warning('query', ...
            'MATLAB:HandleGraphics:ObsoletedProperty:JavaFrame');
        warning('off', ...
            'MATLAB:HandleGraphics:ObsoletedProperty:JavaFrame');
        cleanup_warning = onCleanup(@() warning(warning_state)); %#ok<NASGU>
    catch
    end
    try
        jFrame = get(handle(hFig),'JavaFrame'); %#ok<JAVFM>
        jWindow = [];
        try
            jWindow = jFrame.fHG2Client.getWindow;
        catch
            try
                jWindow = jFrame.fFigureClient.getWindow;
            catch
            end
        end
        if ~isempty(jWindow)
            jWindow.setAlwaysOnTop(logical(tf));
        end
    catch
        % Pas de fallback par figure(hFig) : cela volerait le focus au tuner.
    end
end

function comments = normalize_metric_comments(value)
    fields = metric_comment_fields();
    comments = struct();
    for k = 1:numel(fields)
        comments.(fields{k}) = '';
    end
    if ~isstruct(value) || isempty(value)
        return;
    end
    for k = 1:numel(fields)
        fieldName = fields{k};
        if isfield(value,fieldName)
            comments.(fieldName) = metric_comment_to_char(value.(fieldName));
        end
    end
end

function flags = default_metric_comment_flags()
    fields = metric_comment_fields();
    flags = struct();
    for k = 1:numel(fields)
        flags.(fields{k}) = false;
    end
end

function flags = normalize_metric_comment_flags(value)
    flags = default_metric_comment_flags();
    if ~isstruct(value) || isempty(value)
        return;
    end
    fields = metric_comment_fields();
    for k = 1:numel(fields)
        fieldName = fields{k};
        if isfield(value,fieldName) && ~isempty(value.(fieldName))
            flags.(fieldName) = logical(value.(fieldName)(1));
        end
    end
end

function fields = metric_comment_fields()
    fields = { ...
        'frequency', ...
        'bursts', ...
        'pairwise', ...
        'states', ...
        'motion_modulation', ...
        'sce', ...
        'clusters'};
end

function value = metric_comment_to_char(value)
    if isempty(value)
        value = '';
        return;
    end
    while iscell(value) && numel(value)==1
        value = value{1};
        if isempty(value)
            value = '';
            return;
        end
    end
    if iscell(value)
        parts = cellfun(@metric_comment_to_char,value(:),'UniformOutput',false);
        value = strjoin(parts,newline);
    elseif isstring(value)
        value(ismissing(value)) = "";
        value = char(strjoin(value(:),newline));
    elseif ischar(value)
        if size(value,1) > 1
            parts = cellstr(value);
            parts = cellfun(@deblank,parts,'UniformOutput',false);
            value = strjoin(parts,newline);
        end
    else
        value = char(string(value));
    end
end

function save_metric_comment_from_figure(tuner_fig,results_fig)
    if isempty(tuner_fig) || ~ishghandle(tuner_fig) || ...
            isempty(results_fig) || ~isgraphics(results_fig,'figure') || ...
            ~isappdata(results_fig,'metrics_measure') || ...
            ~isappdata(results_fig,'metrics_comment_edit')
        return;
    end
    measure_name = lower(strtrim(char(string( ...
        getappdata(results_fig,'metrics_measure')))));
    if ~ismember(measure_name,metric_comment_fields())
        return;
    end
    hEdit = getappdata(results_fig,'metrics_comment_edit');
    if isempty(hEdit) || ~isgraphics(hEdit)
        return;
    end
    comments = normalize_metric_comments(getappdata(tuner_fig,'metric_comments'));
    new_comment = metric_comment_to_char(get(hEdit,'String'));
    if strcmp(comments.(measure_name),new_comment)
        return;
    end
    comments.(measure_name) = new_comment;
    flags = default_metric_comment_flags();
    if isappdata(tuner_fig,'metric_comments_modified')
        flags = normalize_metric_comment_flags( ...
            getappdata(tuner_fig,'metric_comments_modified'));
    end
    flags.(measure_name) = true;
    setappdata(tuner_fig,'metric_comments',comments);
    setappdata(tuner_fig,'metric_comments_modified',flags);
end

function commit_open_metric_comment(tuner_fig)
    if isempty(tuner_fig) || ~ishghandle(tuner_fig) || ...
            ~isappdata(tuner_fig,'metrics_results_figure')
        return;
    end
    results_fig = getappdata(tuner_fig,'metrics_results_figure');
    if ~isempty(results_fig) && isgraphics(results_fig,'figure')
        save_metric_comment_from_figure(tuner_fig,results_fig);
    end
end

function show_tuner_metrics_figure( ...
        tuner_fig,measure_name,activity,network,data_metrics,sampling_rate,plane_index)
    if isempty(tuner_fig) || ~ishghandle(tuner_fig)
        return;
    end
    measure_name = lower(strtrim(char(string(measure_name))));
    old_fig = [];
    if isappdata(tuner_fig,'metrics_results_figure')
        old_fig = getappdata(tuner_fig,'metrics_results_figure');
    end
    if ~isempty(old_fig) && isgraphics(old_fig)
        save_metric_comment_from_figure(tuner_fig,old_fig);
        delete(old_fig);
    end

    switch measure_name
        case 'bursts'
            fig_name = 'Bursts';
            fig_pos = [0.15 0.08 0.70 0.82];
        case 'frequency'
            fig_name = 'Frequency';
            fig_pos = [0.25 0.22 0.50 0.56];
        case 'pairwise'
            fig_name = 'Correlations';
            fig_pos = [0.18 0.22 0.64 0.56];
        case 'motion_modulation'
            fig_name = 'Motion modulation';
            fig_pos = [0.18 0.12 0.64 0.72];
        case 'sce'
            fig_name = 'SCEs';
            fig_pos = [0.12 0.04 0.76 0.90];
        case 'states'
            fig_name = 'States';
            % Meme taille de figure que les SCEs afin que le raster ait
            % exactement la meme largeur et la meme hauteur utile.
            fig_pos = [0.12 0.04 0.76 0.90];
        case 'clusters'
            fig_name = 'Clusters';
            % Meme format que la figure SCEs : resume, raster, detection
            % temporelle, puis modele nul.
            fig_pos = [0.12 0.04 0.76 0.90];
        otherwise
            fig_name = 'Metrics';
            fig_pos = [0.20 0.12 0.60 0.76];
    end

    results_fig = figure( ...
        'Name',fig_name, ...
        'NumberTitle','off', ...
        'Color','w', ...
        'Units','normalized', ...
        'Position',fig_pos, ...
        'MenuBar','none', ...
        'ToolBar','figure', ...
        'Tag','fig_tuner_metrics_results');

    set_secondary_figure_always_on_top(results_fig,true);
    setappdata(tuner_fig,'metrics_results_figure',results_fig);
    setappdata(results_fig,'tuner_figure',tuner_fig);
    setappdata(results_fig,'metrics_measure',measure_name);
    setappdata(results_fig,'activity',activity);
    setappdata(results_fig,'network',network);
    setappdata(results_fig,'data_metrics',data_metrics);
    setappdata(results_fig,'sampling_rate',sampling_rate);
    setappdata(results_fig,'plane_index',plane_index);

    % Zone de tracé + encadré commentaire commun à toutes les métriques.
    % Les figures qui contiennent un raster gardent une petite marge a droite
    % pour reproduire le curseur vertical + la fleche du raster principal.
    has_metrics_raster_navigation = ...
        ismember(measure_name,{'states','sce','clusters'});
    if has_metrics_raster_navigation
        plot_panel_width = 0.945;
    else
        plot_panel_width = 0.98;
    end
    plot_panel = uipanel( ...
        'Parent',results_fig, ...
        'Units','normalized', ...
        'Position',[0.01 0.135 plot_panel_width 0.855], ...
        'BorderType','none', ...
        'BackgroundColor','w', ...
        'Tag','panel_metrics_plots');
    comment_panel = uipanel( ...
        'Parent',results_fig, ...
        'Units','normalized', ...
        'Position',[0.01 0.010 0.98 0.115], ...
        'Title','Commentaire', ...
        'FontWeight','bold', ...
        'BackgroundColor',[0.97 0.97 0.97], ...
        'Tag','panel_metrics_comment');
    comments = normalize_metric_comments(getappdata(tuner_fig,'metric_comments'));
    current_comment = comments.(measure_name);
    hCommentEdit = uicontrol( ...
        'Parent',comment_panel, ...
        'Style','edit', ...
        'Units','normalized', ...
        'Position',[0.015 0.12 0.820 0.76], ...
        'String',current_comment, ...
        'HorizontalAlignment','left', ...
        'Max',10, ...
        'Min',0, ...
        'BackgroundColor','w', ...
        'Tag','edit_metrics_comment');
    uicontrol( ...
        'Parent',comment_panel, ...
        'Style','pushbutton', ...
        'Units','normalized', ...
        'Position',[0.845 0.20 0.140 0.60], ...
        'String','Sauvegarder', ...
        'FontWeight','bold', ...
        'Callback',@(~,~) save_metric_comment_from_figure( ...
            tuner_fig,results_fig));
    setappdata(results_fig,'metrics_comment_edit',hCommentEdit);

    switch measure_name
        case 'bursts'
            layout = tiledlayout(plot_panel,4,1, ...
                'TileSpacing','compact','Padding','compact');
            setappdata(results_fig,'metrics_ax_freq',nexttile(layout,1,[2 1]));
            axDF = nexttile(layout,3);
            axPA = nexttile(layout,4);
            linkaxes([axDF axPA],'x');
            setappdata(results_fig,'burst_ax_df',axDF);
            setappdata(results_fig,'burst_ax_pa',axPA);

        case 'frequency'
            layout = tiledlayout(plot_panel,1,1, ...
                'TileSpacing','compact','Padding','compact');
            axFreq = nexttile(layout,1);
            setappdata(results_fig,'metrics_ax_freq',axFreq);

        case 'pairwise'
            layout = tiledlayout(plot_panel,1,2, ...
                'TileSpacing','compact','Padding','compact');
            axCorr = nexttile(layout,1);
            axMatrix = nexttile(layout,2);
            setappdata(results_fig,'metrics_ax_corr',axCorr);
            setappdata(results_fig,'metrics_ax_corr_matrix',axMatrix);

        case 'motion_modulation'
            layout = tiledlayout(plot_panel,2,1, ...
                'TileSpacing','compact','Padding','compact');
            axMotion = nexttile(layout,1);
            axMotionEnergy = nexttile(layout,2);
            setappdata(results_fig,'metrics_ax_motion',axMotion);
            setappdata(results_fig,'metrics_ax_motion_energy',axMotionEnergy);

        case 'sce'
            % Lecture volontairement simple : distribution, raster,
            % detection temporelle, puis un resume textuel compact du seuil.
            % Le resume remplace les courbes/barres du modele nul qui
            % rendaient l'interpretation difficile.
            layout = tiledlayout(plot_panel,6,1, ...
                'TileSpacing','compact','Padding','compact');
            axSCE = nexttile(layout,1);
            axSCERaster = nexttile(layout,2,[2 1]);
            axSCEActive = nexttile(layout,4,[2 1]);
            axSCENull = nexttile(layout,6);
            linkaxes([axSCERaster axSCEActive],'x');
            setappdata(results_fig,'metrics_ax_sce',axSCE);
            setappdata(results_fig,'metrics_ax_sce_raster',axSCERaster);
            setappdata(results_fig,'metrics_ax_sce_active',axSCEActive);
            setappdata(results_fig,'metrics_ax_sce_null',axSCENull);

        case 'states'
            % Figure States :
            %   - raster en haut, grand (3/6 de la hauteur) ;
            %   - etat moyen juste en dessous, compact (1/6) ;
            %   - trace de la cellule courante en bas (2/6).
            layout = tiledlayout(plot_panel,6,1, ...
                'TileSpacing','compact','Padding','compact');
            axStateRaster = nexttile(layout,1,[3 1]);
            axStateMean = nexttile(layout,4,[1 1]);
            axStateTrace = nexttile(layout,5,[2 1]);
            linkaxes([axStateRaster axStateMean axStateTrace],'x');
            setappdata(results_fig,'metrics_ax_state_mean', ...
                axStateMean);
            setappdata(results_fig,'metrics_ax_state_raster',axStateRaster);
            setappdata(results_fig,'metrics_ax_state_trace',axStateTrace);

        case 'clusters'
            % Figure Clusters calquee sur la structure de la figure SCEs :
            % stabilite des clusters, raster colore, detection des evenements
            % d'assemblee, puis distribution nulle du nombre de cellules.
            layout = tiledlayout(plot_panel,6,1, ...
                'TileSpacing','compact','Padding','compact');
            axClustersStability = nexttile(layout,1);
            axClustersRaster = nexttile(layout,2,[2 1]);
            axClustersActive = nexttile(layout,4,[2 1]);
            axClustersNull = nexttile(layout,6);
            linkaxes([axClustersRaster axClustersActive],'x');
            setappdata(results_fig,'metrics_ax_clusters_stability', ...
                axClustersStability);
            setappdata(results_fig,'metrics_ax_clusters_raster', ...
                axClustersRaster);
            setappdata(results_fig,'metrics_ax_clusters_active', ...
                axClustersActive);
            setappdata(results_fig,'metrics_ax_clusters_null', ...
                axClustersNull);
    end

    setappdata(results_fig,'metrics_layout',layout);
    initialize_metrics_raster_navigation(tuner_fig,results_fig);
    set(results_fig,'CloseRequestFcn', ...
        @(src,~) close_tuner_metrics_figure(tuner_fig,src));

    refresh_tuner_metrics_figure(tuner_fig);
    if ismember(measure_name,{'states','motion_modulation','sce','clusters'}) && ...
            isappdata(tuner_fig,'shared_movie_time')
        sync_metrics_time_cursor( ...
            tuner_fig,getappdata(tuner_fig,'shared_movie_time'));
    end
end

function close_tuner_metrics_figure(tuner_fig,results_fig)
    save_metric_comment_from_figure(tuner_fig,results_fig);
    if ~isempty(tuner_fig) && ishghandle(tuner_fig) && ...
            isappdata(tuner_fig,'metrics_results_figure')
        stored = getappdata(tuner_fig,'metrics_results_figure');
        if isequal(stored,results_fig)
            setappdata(tuner_fig,'metrics_results_figure',[]);
        end
    end
    if ~isempty(results_fig) && isgraphics(results_fig)
        delete(results_fig);
    end
end

function refresh_tuner_metrics_figure(tuner_fig)
    if isempty(tuner_fig) || ~ishghandle(tuner_fig) || ...
            ~isappdata(tuner_fig,'metrics_results_figure')
        return;
    end
    results_fig = getappdata(tuner_fig,'metrics_results_figure');
    if isempty(results_fig) || ~isgraphics(results_fig)
        return;
    end
    required = {'metrics_measure','activity','network','data_metrics', ...
        'sampling_rate','plane_index','metrics_layout'};
    for k = 1:numel(required)
        if ~isappdata(results_fig,required{k})
            return;
        end
    end

    measure_name = getappdata(results_fig,'metrics_measure');
    activity = getappdata(results_fig,'activity');
    network = getappdata(results_fig,'network');
    data_metrics = getappdata(results_fig,'data_metrics');
    sampling_rate = getappdata(results_fig,'sampling_rate');
    plane_index = getappdata(results_fig,'plane_index');
    layout = getappdata(results_fig,'metrics_layout');

    selection_info = get_metrics_selection_for_current_cell( ...
        tuner_fig,data_metrics,plane_index);
    if ismember(measure_name,{'sce','clusters'})
        title(layout,sprintf('%s | %s | Plan %d', ...
            char(string(getappdata(tuner_fig,'animal'))), ...
            char(string(getappdata(tuner_fig,'date'))), ...
            plane_index-1), ...
            'Interpreter','none','FontWeight','bold');
    else
        title(layout,sprintf('%s | %s | Plan %d | Cellule %d', ...
            char(string(getappdata(tuner_fig,'animal'))), ...
            char(string(getappdata(tuner_fig,'date'))), ...
            plane_index-1,selection_info.cell_id), ...
            'Interpreter','none','FontWeight','bold');
    end

    switch measure_name
        case 'bursts'
            ax = getappdata(results_fig,'metrics_ax_freq');
            current = activity.rates(activity.source_cell_ids==selection_info.cell_id);
            if isempty(current)
                current = NaN;
            end
            label = sprintf('Moyenne : %.2f bursts/min',mean(activity.rates,'omitnan'));
            plot_metric_histogram_with_current_bin(ax,activity.rates,current, ...
                'Taux de bursts par cellule','Bursts / minute valide',label,[]);
            subtitle(ax,'Au moins 3 PA, espacés de 0,5 s au maximum');
            axDF = getappdata(results_fig,'burst_ax_df');
            axPA = getappdata(results_fig,'burst_ax_pa');
            cla(axDF);
            cla(axPA);
            row = find(activity.source_cell_ids==selection_info.cell_id,1);
            if isempty(row) || size(activity.counts,2)==0
                title(axDF,'Aucune trace analysée pour cette cellule');
                return;
            end
            counts = full(double(activity.counts(row,:)));
            frames = activity.burst_frames{row};
            fs = getappdata(tuner_fig,'fs_plane');
            t = (plane_index-1)/getappdata(tuner_fig,'fs_motion') + (0:numel(counts)-1)/fs;
            DF = getappdata(tuner_fig,'DF_sg');
            trace = tuner_display_trace(DF(selection_info.cell_id,:),getappdata(tuner_fig,'opts'));
            trace = trace(1:numel(counts));
            trace(activity.bad_frames) = NaN;
            plot(axDF,t,trace,'k-');
            title(axDF,sprintf('Cellule %d',selection_info.cell_id));
            ylabel(axDF,'ΔF/F');
            counts(activity.bad_frames) = NaN;
            events = find(counts>0);
            stem(axPA,t(events),counts(events),'Color',[0.35 0.35 0.35], ...
                'Marker','none');
            hold(axPA,'on');
            stem(axPA,t(frames),counts(frames),'r','Marker','.', ...
                'LineWidth',1.2);
            hold(axPA,'off');
            ylabel(axPA,'PA / image');
            xlabel(axPA,'Temps (s)');
            title(axPA,'En rouge : PA comptabilisés dans un burst');
            xlim(axPA,[t(1) max(t(end),t(1)+1/fs)]);

        case 'frequency'
            if ~isappdata(results_fig,'metrics_ax_freq')
                return;
            end
            axFreq = getappdata(results_fig,'metrics_ax_freq');
            if isempty(axFreq) || ~isgraphics(axFreq,'axes')
                return;
            end
            [freq_values,current_freq,population_label] = ...
                get_tuner_frequency_distribution( ...
                    activity,selection_info,plane_index);
            plot_metric_histogram_with_current_bin( ...
                axFreq,freq_values,current_freq, ...
                'Fréquence d''activité','Événements / min', ...
                population_label,[]);

        case 'pairwise'
            if ~isappdata(results_fig,'metrics_ax_corr') || ...
                    ~isappdata(results_fig,'metrics_ax_corr_matrix')
                return;
            end
            axCorr = getappdata(results_fig,'metrics_ax_corr');
            axMatrix = getappdata(results_fig,'metrics_ax_corr_matrix');
            if isempty(axCorr) || isempty(axMatrix) || ...
                    ~isgraphics(axCorr,'axes') || ...
                    ~isgraphics(axMatrix,'axes')
                return;
            end
            [corr_values,current_corr,corr_label,C,x_label,y_label] = ...
                get_tuner_correlation_distribution( ...
                    network,selection_info);
            plot_metric_histogram_with_current_bin( ...
                axCorr,corr_values,current_corr, ...
                'Corrélations pairwise', ...
                'Corrélation de Pearson maximale',corr_label,[]);

            cla(axMatrix);
            if isempty(C)
                colorbar(axMatrix,'off');
                axis(axMatrix,'off');
                title(axMatrix,'Matrice de corrélation indisponible');
            else
                matrix_image = imagesc(axMatrix,C,[-1 1]);
                matrix_image.AlphaData = isfinite(C);
                axis(axMatrix,'on');
                axis(axMatrix,'image');
                set(axMatrix,'Color',[0.8 0.8 0.8]);
                xlabel(axMatrix,x_label);
                ylabel(axMatrix,y_label);
                title(axMatrix,'Matrice de corrélation');
                cb = colorbar(axMatrix);
                cb.Label.String = 'r de Pearson';
            end

        case 'motion_modulation'
            if ~isappdata(results_fig,'metrics_ax_motion') || ...
                    ~isappdata(results_fig,'metrics_ax_motion_energy')
                return;
            end
            axMotion = getappdata(results_fig,'metrics_ax_motion');
            axMotionEnergy = getappdata( ...
                results_fig,'metrics_ax_motion_energy');
            if isempty(axMotion) || isempty(axMotionEnergy) || ...
                    ~isgraphics(axMotion,'axes') || ...
                    ~isgraphics(axMotionEnergy,'axes')
                return;
            end
            [motion_values,current_motion,population_mean,motion_label] = ...
                get_tuner_motion_modulation_distribution( ...
                    activity,selection_info,plane_index);
            plot_metric_histogram_with_current_bin( ...
                axMotion,motion_values,current_motion, ...
                'Motion Modulation Index', ...
                '(f_{active} - f_{inactive}) / (f_{active} + f_{inactive})', ...
                motion_label,[]);
            if isfinite(population_mean)
                hold(axMotion,'on');
                xline(axMotion,population_mean,'k--','LineWidth',1.6, ...
                    'Label',sprintf('Moyenne: %.3g',population_mean), ...
                    'LabelVerticalAlignment','bottom', ...
                    'LabelHorizontalAlignment','left');
                hold(axMotion,'off');
            end
            plot_tuner_motion_energy_diagnostic( ...
                axMotionEnergy,tuner_fig,data_metrics,activity, ...
                selection_info,sampling_rate,plane_index);
            if isappdata(tuner_fig,'shared_movie_time')
                sync_metrics_time_cursor( ...
                    tuner_fig,getappdata(tuner_fig,'shared_movie_time'));
            end

        case 'sce'
            required_axes = {'metrics_ax_sce', ...
                'metrics_ax_sce_raster','metrics_ax_sce_active', ...
                'metrics_ax_sce_null'};
            for k = 1:numel(required_axes)
                if ~isappdata(results_fig,required_axes{k})
                    return;
                end
            end
            axSCE = getappdata(results_fig,'metrics_ax_sce');
            axSCERaster = getappdata(results_fig,'metrics_ax_sce_raster');
            axSCEActive = getappdata(results_fig,'metrics_ax_sce_active');
            axSCENull = getappdata(results_fig,'metrics_ax_sce_null');
            if any(~isgraphics([axSCE axSCERaster axSCEActive axSCENull],'axes'))
                return;
            end
            [sce_values,current_sce,sce_label] = ...
                get_tuner_sce_distribution(activity,selection_info);
            plot_metric_histogram_with_current_bin( ...
                axSCE,sce_values,current_sce, ...
                'Fréquence de participation aux SCEs', ...
                'Participations aux SCEs / min',sce_label,[]);
            % Les panneaux temporels SCE sont independants de la cellule
            % courante. Les tracer UNE SEULE FOIS a l'ouverture de la figure.
            % Un changement de cellule ne doit jamais effacer/reconstruire le
            % raster complementaire (sinon on voit transitoirement le raster
            % complet avant l'application du crop pre-stimulation).
            sce_static_plotted = false;
            if isappdata(results_fig,'metrics_sce_static_plotted')
                value = getappdata(results_fig,'metrics_sce_static_plotted');
                sce_static_plotted = isscalar(value) && logical(value);
            end
            if ~sce_static_plotted
                plot_tuner_sce_panels( ...
                    axSCERaster,axSCEActive,axSCENull, ...
                    activity,sampling_rate,tuner_fig);
                % Memoriser la fenetre temporelle reellement affichee apres
                % le crop des donnees analysees. Elle sert de borne dure lors
                % d'une synchronisation ulterieure avec le raster principal.
                sce_analysis_xlim = xlim(axSCERaster);
                if numel(sce_analysis_xlim)==2 && ...
                        all(isfinite(sce_analysis_xlim)) && ...
                        diff(sce_analysis_xlim)>0
                    setappdata(results_fig,'metrics_sce_analysis_xlim', ...
                        sce_analysis_xlim);
                end
                setappdata(results_fig,'metrics_sce_static_plotted',true);
            end
            % Ne pas resynchroniser le curseur global ici : aucun axe
            % temporel SCE n'est efface lors d'un changement de cellule.
            % Cela garantit que le raster SCE reste totalement intact.

        case 'states'
            required_axes = {'metrics_ax_state_mean', ...
                'metrics_ax_state_raster','metrics_ax_state_trace'};
            for k = 1:numel(required_axes)
                if ~isappdata(results_fig,required_axes{k})
                    return;
                end
            end
            axStateMean = getappdata( ...
                results_fig,'metrics_ax_state_mean');
            axStateRaster = getappdata(results_fig,'metrics_ax_state_raster');
            axStateTrace = getappdata(results_fig,'metrics_ax_state_trace');
            if any(~isgraphics( ...
                    [axStateMean axStateRaster axStateTrace],'axes'))
                return;
            end
            % Raster + etat moyen = panneaux de population, independants
            % de la cellule selectionnee. Ils sont construits UNE SEULE FOIS
            % a l'ouverture de la figure complementaire. Lors d'un changement
            % de cellule, seule la trace individuelle doit etre mise a jour.
            state_static_plotted = false;
            if isappdata(results_fig,'metrics_states_static_plotted')
                value = getappdata(results_fig,'metrics_states_static_plotted');
                state_static_plotted = isscalar(value) && logical(value);
            end
            if ~state_static_plotted
                plot_tuner_state_mean( ...
                    axStateMean,activity,data_metrics,sampling_rate, ...
                    plane_index,tuner_fig);
                plot_tuner_state_raster( ...
                    axStateRaster,activity,data_metrics,sampling_rate, ...
                    plane_index,tuner_fig);
                % Fenetre X definitive de la partie effectivement analysee.
                % Elle ne doit jamais etre agrandie par un changement de
                % cellule dans le tuner principal.
                state_analysis_xlim = xlim(axStateRaster);
                if numel(state_analysis_xlim)==2 && ...
                        all(isfinite(state_analysis_xlim)) && ...
                        diff(state_analysis_xlim)>0
                    setappdata(results_fig,'metrics_states_analysis_xlim', ...
                        state_analysis_xlim);
                end
                setappdata(results_fig,'metrics_states_static_plotted',true);
            end

            % Seule cette partie depend de la cellule courante.
            plot_tuner_state_trace( ...
                axStateTrace,activity,data_metrics,sampling_rate, ...
                plane_index,tuner_fig);

            % Le cla() de la trace supprime uniquement son propre curseur.
            % Le recreer sur CET axe seulement, sans toucher au raster ni a
            % la courbe d'etat moyen.
            if isappdata(tuner_fig,'shared_movie_time')
                sync_metrics_time_cursor_on_axis( ...
                    tuner_fig,results_fig, ...
                    'metrics_ax_state_trace', ...
                    'metrics_time_cursor_state_trace', ...
                    getappdata(tuner_fig,'shared_movie_time'));
            end

        case 'clusters'
            required_axes = {'metrics_ax_clusters_stability', ...
                'metrics_ax_clusters_raster','metrics_ax_clusters_active', ...
                'metrics_ax_clusters_null'};
            for k = 1:numel(required_axes)
                if ~isappdata(results_fig,required_axes{k})
                    return;
                end
            end
            axClustersStability = getappdata( ...
                results_fig,'metrics_ax_clusters_stability');
            axClustersRaster = getappdata( ...
                results_fig,'metrics_ax_clusters_raster');
            axClustersActive = getappdata( ...
                results_fig,'metrics_ax_clusters_active');
            axClustersNull = getappdata( ...
                results_fig,'metrics_ax_clusters_null');
            if any(~isgraphics([axClustersStability axClustersRaster ...
                    axClustersActive axClustersNull],'axes'))
                return;
            end

            clusters_static_plotted = false;
            if isappdata(results_fig,'metrics_clusters_static_plotted')
                value = getappdata( ...
                    results_fig,'metrics_clusters_static_plotted');
                clusters_static_plotted = ...
                    isscalar(value) && logical(value);
            end
            if ~clusters_static_plotted
                plot_tuner_clusters_panels( ...
                    axClustersStability,axClustersRaster, ...
                    axClustersActive,axClustersNull, ...
                    activity,sampling_rate,tuner_fig);
                clusters_analysis_xlim = xlim(axClustersRaster);
                if numel(clusters_analysis_xlim)==2 && ...
                        all(isfinite(clusters_analysis_xlim)) && ...
                        diff(clusters_analysis_xlim)>0
                    setappdata(results_fig, ...
                        'metrics_clusters_analysis_xlim', ...
                        clusters_analysis_xlim);
                end
                setappdata(results_fig, ...
                    'metrics_clusters_static_plotted',true);
            end
    end

    % La cellule courante peut changer sans retracer les panneaux statiques
    % States/SCEs/Clusters. Le curseur et la fleche, eux, doivent suivre
    % immediatement cette nouvelle cellule.
    update_metrics_raster_navigation(tuner_fig,results_fig);
end

function selection_info = get_metrics_selection_for_current_cell( ...
        tuner_fig,data_metrics,p)
    cid = getappdata(tuner_fig,'cell_id');
    if isempty(cid) || ~isscalar(cid) || ~isfinite(double(cid))
        cid = NaN;
    else
        cid = round(double(cid));
    end
    cell_type = lower(strtrim(char(string(getappdata(tuner_fig,'cell_type')))));
    gcamp_ids = get_metrics_source_cell_ids(data_metrics,'gcamp_plane',p);
    mtor_ids = get_metrics_source_cell_ids(data_metrics,'electroporated_plane',p);

    selection_info = struct( ...
        'cell_id',cid, ...
        'population','', ...
        'local_index',[], ...
        'combined_index',[], ...
        'is_combined',strcmp(cell_type,'combined'), ...
        'included',false);

    if strcmp(cell_type,'combined')
        all_mtor_ids = zeros(0,1);
        if isappdata(tuner_fig,'electroporated_indices')
            value = getappdata(tuner_fig,'electroporated_indices');
            if isnumeric(value)
                all_mtor_ids = round(double(value(:)));
                all_mtor_ids = all_mtor_ids(isfinite(all_mtor_ids));
            end
        end
        if ismember(cid,all_mtor_ids)
            idx_m = find(mtor_ids==cid,1);
            selection_info.population = 'electroporated';
            selection_info.local_index = idx_m;
            if ~isempty(idx_m)
                selection_info.combined_index = numel(gcamp_ids) + idx_m;
            end
        else
            idx_g = find(gcamp_ids==cid,1);
            selection_info.population = 'gcamp';
            selection_info.local_index = idx_g;
            selection_info.combined_index = idx_g;
        end
    elseif contains(cell_type,'electroporated') || strcmp(cell_type,'mtor')
        selection_info.population = 'electroporated';
        selection_info.local_index = find(mtor_ids==cid,1);
    else
        selection_info.population = 'gcamp';
        selection_info.local_index = find(gcamp_ids==cid,1);
    end
    selection_info.included = ~isempty(selection_info.local_index);
end

function ids = get_metrics_source_cell_ids(data_metrics,branch,p)
    ids = zeros(0,1);
    if ~isstruct(data_metrics) || ~isfield(data_metrics,branch) || ...
            ~isstruct(data_metrics.(branch)) || ...
            ~isfield(data_metrics.(branch),'source_cell_ids_by_plane') || ...
            ~iscell(data_metrics.(branch).source_cell_ids_by_plane) || ...
            isempty(data_metrics.(branch).source_cell_ids_by_plane) || ...
            ~iscell(data_metrics.(branch).source_cell_ids_by_plane{1}) || ...
            numel(data_metrics.(branch).source_cell_ids_by_plane{1}) < p
        return;
    end
    value = data_metrics.(branch).source_cell_ids_by_plane{1}{p};
    if isnumeric(value)
        ids = round(double(value(:)));
        ids = ids(isfinite(ids));
    end
end

function [values,current_value,label] = ...
    get_tuner_frequency_distribution(activity,selection_info,p)
    values = [];
    current_value = NaN;
    label = 'Population indisponible';
    if strcmp(selection_info.population,'electroporated')
        branch = 'electroporated_plane';
        label = 'Cellules électroporées';
    else
        branch = 'gcamp_plane';
        label = 'Cellules GCaMP';
    end
    if ~isstruct(activity) || ~isfield(activity,branch) || ...
            ~isstruct(activity.(branch)) || ...
            ~isfield(activity.(branch),'activity')
        return;
    end
    A = activity.(branch).activity;
    if ~isfield(A,'freq_by_plane') || ~iscell(A.freq_by_plane) || ...
            numel(A.freq_by_plane) < p || isempty(A.freq_by_plane{p})
        return;
    end
    raw = double(A.freq_by_plane{p}(:));
    values = raw(isfinite(raw));
    idx = selection_info.local_index;
    if ~isempty(idx) && idx>=1 && idx<=numel(raw) && isfinite(raw(idx))
        current_value = raw(idx);
    end
end

function [values,current_value,label] = ...
    get_tuner_sce_distribution(activity,selection_info)
    values = [];
    current_value = NaN;
    label = 'Population indisponible';

    if selection_info.is_combined
        label = 'Toutes les cellules du tuner';
        idx = selection_info.combined_index;
    elseif strcmp(selection_info.population,'electroporated')
        label = 'Cellules électroporées';
        idx = selection_info.local_index;
    else
        label = 'Cellules GCaMP';
        idx = selection_info.local_index;
    end

    if ~isstruct(activity) || ...
            ~isfield(activity,'sce_frequency_per_cell_per_min') || ...
            isempty(activity.sce_frequency_per_cell_per_min)
        return;
    end

    raw = double(activity.sce_frequency_per_cell_per_min(:));
    values = raw(isfinite(raw));
    if ~isempty(idx) && isscalar(idx) && isfinite(double(idx))
        idx = round(double(idx));
        if idx >= 1 && idx <= numel(raw) && isfinite(raw(idx))
            current_value = raw(idx);
        end
    end
end

function [values,current_value,population_mean,label] = ...
    get_tuner_motion_modulation_distribution(activity,selection_info,p)
    values = [];
    current_value = NaN;
    population_mean = NaN;
    label = 'Population indisponible';

    if strcmp(selection_info.population,'electroporated')
        branch = 'electroporated_plane';
        label = 'Cellules électroporées';
    else
        branch = 'gcamp_plane';
        label = 'Cellules GCaMP';
    end

    if ~isstruct(activity) || ~isfield(activity,branch) || ...
            ~isstruct(activity.(branch)) || ...
            ~isfield(activity.(branch),'activity')
        return;
    end

    A = activity.(branch).activity;
    if ~isfield(A,'motion_modulation_index_by_plane') || ...
            ~iscell(A.motion_modulation_index_by_plane) || ...
            numel(A.motion_modulation_index_by_plane) < p || ...
            isempty(A.motion_modulation_index_by_plane{p})
        return;
    end

    raw = double(A.motion_modulation_index_by_plane{p}(:));
    values = raw(isfinite(raw));

    if ~isempty(values)
        population_mean = mean(values,'omitnan');
    end
    if isfield(A,'mean_motion_modulation_index_by_plane') && ...
            iscell(A.mean_motion_modulation_index_by_plane) && ...
            numel(A.mean_motion_modulation_index_by_plane) >= p && ...
            ~isempty(A.mean_motion_modulation_index_by_plane{p}) && ...
            isfinite(double(A.mean_motion_modulation_index_by_plane{p}))
        population_mean = double(A.mean_motion_modulation_index_by_plane{p});
    end

    idx = selection_info.local_index;
    if ~isempty(idx) && idx>=1 && idx<=numel(raw) && isfinite(raw(idx))
        current_value = raw(idx);
    end
end

function plot_tuner_motion_energy_diagnostic( ...
        ax,tuner_fig,data_metrics,activity,selection_info,sampling_rate,p)
    cla(ax);
    box(ax,'on');
    hold(ax,'on');

    motion_energy = [];
    fs_motion = NaN;
    if isappdata(tuner_fig,'motion_energy')
        motion_energy = getappdata(tuner_fig,'motion_energy');
    end
    if isappdata(tuner_fig,'fs_motion')
        fs_motion = double(getappdata(tuner_fig,'fs_motion'));
    end
    if isempty(motion_energy) || ~isvector(motion_energy) || ...
            ~isfinite(fs_motion) || fs_motion <= 0
        text(ax,0.5,0.5,'Motion energy indisponible', ...
            'Units','normalized','HorizontalAlignment','center');
        xlabel(ax,'Time (s)');
        ylabel(ax,'Motion energy');
        hold(ax,'off');
        return;
    end

    motion_energy = double(motion_energy(:).');
    nPlanes = 1;
    if isappdata(tuner_fig,'metrics_context')
        context = getappdata(tuner_fig,'metrics_context');
        if isstruct(context) && isfield(context,'nPlanes') && ...
                isfinite(double(context.nPlanes)) && double(context.nPlanes)>=1
            nPlanes = max(1,round(double(context.nPlanes)));
        end
    end

    nFramesPlane = get_metrics_motion_plan_frame_count(data_metrics,p);
    if nFramesPlane > 0
        global_last = p + (nFramesPlane-1)*nPlanes;
        nMotion = min(numel(motion_energy),max(1,global_last));
    else
        nMotion = numel(motion_energy);
    end
    motion_energy = motion_energy(1:nMotion);
    t_motion = (0:nMotion-1) ./ fs_motion;
    plot(ax,t_motion,motion_energy,'k-','LineWidth',1.0, ...
        'DisplayName','Motion energy');

    finite_energy = motion_energy(isfinite(motion_energy));
    if isempty(finite_energy)
        yLimits = [0 1];
    else
        lo = min(finite_energy);
        hi = max(finite_energy);
        if hi > lo
            pad = 0.08*(hi-lo);
        else
            pad = max(1,0.08*max(1,abs(lo)));
        end
        yLimits = [lo-pad hi+pad];
    end
    ylim(ax,yLimits);
    if ~isempty(t_motion)
        xlim(ax,[0 max(1/fs_motion,t_motion(end))]);
    end

    diagnostics = get_tuner_motion_episode_diagnostics( ...
        activity,selection_info,p);
    green = [0.10 0.60 0.10];
    red = [0.85 0.12 0.12];
    box_y = yLimits(1) + 0.015*diff(yLimits);
    box_h = 0.970*diff(yLimits);

    nEpisodes = min([ ...
        numel(diagnostics.start_frames), ...
        numel(diagnostics.end_frames), ...
        numel(diagnostics.valid)]);
    for k = 1:nEpisodes
        start_plane = diagnostics.start_frames(k);
        end_plane = diagnostics.end_frames(k);
        if ~isfinite(start_plane) || ~isfinite(end_plane)
            continue;
        end
        global_start = p + (double(start_plane)-1)*nPlanes;
        global_end = p + (double(end_plane)-1)*nPlanes;
        t1 = max(0,(global_start-1)/fs_motion);
        t2 = (global_end-1)/fs_motion + 1/max(eps,sampling_rate);
        if isempty(t_motion) || t1 > t_motion(end)
            continue;
        end
        t2 = min(t2,t_motion(end)+1/fs_motion);
        width = max(1/fs_motion,t2-t1);
        if diagnostics.valid(k)
            edge_color = green;
        else
            edge_color = red;
        end
        rectangle(ax,'Position',[t1 box_y width box_h], ...
            'EdgeColor',edge_color,'LineWidth',1.8, ...
            'LineStyle','-','Clipping','on');
    end

    hValid = plot(ax,NaN,NaN,'-','Color',green,'LineWidth',1.8, ...
        'DisplayName','Active period validated');
    hRejected = plot(ax,NaN,NaN,'-','Color',red,'LineWidth',1.8, ...
        'DisplayName','Active period rejected');
    legend(ax,[hValid hRejected],'Location','best');

    mean_bad = diagnostics.mean_badframes_pct;
    if isfinite(mean_bad)
        mean_text = sprintf( ...
            'Mean bad frames in active periods: %.1f %%',mean_bad);
    else
        mean_text = 'Mean bad frames in active periods: n/a';
    end
    title(ax,mean_text,'Interpreter','none');
    xlabel(ax,'Time (s)');
    ylabel(ax,'Motion energy');
    grid(ax,'on');
    hold(ax,'off');
end

function nFrames = get_metrics_motion_plan_frame_count(data_metrics,p)
    nFrames = 0;
    X = get_metrics_plane_matrix( ...
        data_metrics,'gcamp_plane','Raster_gcamp_by_plane',p);
    if isempty(X)
        X = get_metrics_plane_matrix( ...
            data_metrics,'electroporated_plane', ...
            'Raster_electroporated_by_plane',p);
    end
    if ~isempty(X)
        nFrames = size(X,2);
    end
end

function diagnostics = get_tuner_motion_episode_diagnostics( ...
        activity,selection_info,p)
    diagnostics = struct( ...
        'start_frames',zeros(0,1), ...
        'end_frames',zeros(0,1), ...
        'valid',false(0,1), ...
        'badframes_pct',zeros(0,1), ...
        'mean_badframes_pct',NaN);

    if strcmp(selection_info.population,'electroporated')
        branch = 'electroporated_plane';
    else
        branch = 'gcamp_plane';
    end
    if ~isstruct(activity) || ~isfield(activity,branch) || ...
            ~isstruct(activity.(branch)) || ...
            ~isfield(activity.(branch),'activity')
        return;
    end
    A = activity.(branch).activity;

    diagnostics.start_frames = get_motion_diag_cell( ...
        A,'active_episode_start_frames_by_plane',p,zeros(0,1));
    diagnostics.end_frames = get_motion_diag_cell( ...
        A,'active_episode_end_frames_by_plane',p,zeros(0,1));
    diagnostics.valid = logical(get_motion_diag_cell( ...
        A,'active_episode_valid_by_plane',p,false(0,1)));
    diagnostics.badframes_pct = double(get_motion_diag_cell( ...
        A,'active_episode_badframes_pct_by_plane',p,zeros(0,1)));
    mean_value = get_motion_diag_cell( ...
        A,'mean_active_episode_badframes_pct_by_plane',p,NaN);
    if isnumeric(mean_value) && isscalar(mean_value) && isfinite(mean_value)
        diagnostics.mean_badframes_pct = double(mean_value);
    elseif ~isempty(diagnostics.badframes_pct)
        finite_values = diagnostics.badframes_pct( ...
            isfinite(diagnostics.badframes_pct));
        if ~isempty(finite_values)
            diagnostics.mean_badframes_pct = mean(finite_values,'omitnan');
        end
    end
end

function value = get_motion_diag_cell(A,field_name,p,default_value)
    value = default_value;
    if ~isstruct(A) || ~isfield(A,field_name) || ...
            ~iscell(A.(field_name)) || numel(A.(field_name))<p || ...
            isempty(A.(field_name){p})
        return;
    end
    value = A.(field_name){p};
end

function [values,current_value,label,C,x_label,y_label] = ...
    get_tuner_correlation_distribution(network,selection_info)
    idx = selection_info.local_index;
    if isfield(selection_info,'is_combined') && selection_info.is_combined
        group = 'combined';
        idx = selection_info.combined_index;
        label = 'Max Pearson combined';
        x_label = 'Cellules (GCaMP puis électroporées)';
        y_label = x_label;
    elseif strcmp(selection_info.population,'electroporated')
        if isfield(network,'max_corr_gcamp_mtor') && ~isempty(network.max_corr_gcamp_mtor)
            group = 'gcamp_mtor';
            label = 'Max Pearson GCaMP-électroporée';
            x_label = 'Cellules électroporées';
            y_label = 'Cellules GCaMP';
        else
            group = 'mtor_mtor';
            label = 'Max Pearson électroporée-électroporée';
            x_label = 'Cellules électroporées';
            y_label = x_label;
        end
    else
        group = 'gcamp_gcamp';
        label = 'Max Pearson GCaMP-GCaMP';
        x_label = 'Cellules GCaMP';
        y_label = x_label;
    end
    C = [];
    raw = [];
    if isfield(network,['cross_corr_' group])
        C = network.(['cross_corr_' group]);
        raw = network.(['max_corr_' group]);
    end
    values = raw(isfinite(raw));
    current_value = NaN;
    if ~isempty(idx) && idx>=1 && idx<=numel(raw) && isfinite(raw(idx))
        current_value = raw(idx);
    end
end

function [count_values,current_count,duration_values, ...
        current_duration,label] = ...
    get_tuner_burst_distributions( ...
        activity,data_metrics,selection_info,p,sampling_rate)

    count_values = [];
    current_count = NaN;
    duration_values = [];
    current_duration = NaN;
    label = 'Population indisponible';

    if strcmp(selection_info.population,'electroporated')
        branch = 'electroporated_plane';
        threshold_field = 'thresholds_electroporated_by_plane';
        noise_field = 'noise_est_electroporated_by_plane';
        label = 'Cellules électroporées';
    else
        branch = 'gcamp_plane';
        threshold_field = 'thresholds_gcamp_by_plane';
        noise_field = 'noise_est_gcamp_by_plane';
        label = 'Cellules GCaMP';
    end

    if ~isstruct(activity) || ~isfield(activity,branch) || ...
            ~isstruct(activity.(branch)) || ...
            ~isfield(activity.(branch),'activity')
        return;
    end
    A = activity.(branch).activity;
    if ~isfield(A,'burst_intervals_by_plane') || ...
            ~iscell(A.burst_intervals_by_plane) || ...
            numel(A.burst_intervals_by_plane)<p || ...
            ~iscell(A.burst_intervals_by_plane{p})
        return;
    end

    burst_cells = A.burst_intervals_by_plane{p};
    nCells = numel(burst_cells);
    if nCells == 0
        return;
    end

    thresholds = get_metrics_plane_matrix( ...
        data_metrics,branch,threshold_field,p);
    noise_est = get_metrics_plane_matrix( ...
        data_metrics,branch,noise_field,p);

    evaluable = true(nCells,1);
    if isnumeric(thresholds) && numel(thresholds)==nCells && ...
            isnumeric(noise_est) && numel(noise_est)==nCells
        thresholds = double(thresholds(:));
        noise_est = double(noise_est(:));
        evaluable = isfinite(thresholds) & ...
            isfinite(noise_est) & noise_est>0;
    end

    counts = nan(nCells,1);
    mean_duration_s = nan(nCells,1);
    for c = 1:nCells
        if ~evaluable(c)
            continue;
        end
        intervals = burst_cells{c};
        if isempty(intervals)
            counts(c) = 0;
            continue;
        end
        if ~isnumeric(intervals) || size(intervals,2)<2
            counts(c) = 0;
            continue;
        end
        intervals = double(intervals(:,1:2));
        valid_rows = all(isfinite(intervals),2) & ...
            intervals(:,2)>=intervals(:,1);
        intervals = intervals(valid_rows,:);
        counts(c) = size(intervals,1);
        if ~isempty(intervals) && isscalar(sampling_rate) && ...
                isfinite(sampling_rate) && sampling_rate>0
            durations = (intervals(:,2)-intervals(:,1))./sampling_rate;
            durations = durations(isfinite(durations) & durations>=0);
            if ~isempty(durations)
                mean_duration_s(c) = mean(durations,'omitnan');
            end
        end
    end

    count_values = counts(isfinite(counts));
    duration_values = mean_duration_s(isfinite(mean_duration_s));

    idx = selection_info.local_index;
    if ~isempty(idx) && idx>=1 && idx<=nCells
        if isfinite(counts(idx))
            current_count = counts(idx);
        end
        if isfinite(mean_duration_s(idx))
            current_duration = mean_duration_s(idx);
        end
    end
end

function plot_tuner_state_mean( ...
        ax,activity,data_metrics,sampling_rate,p,tuner_fig)
    cla(ax);
    axis(ax,'on');

    [combined_state,~,display_ids,fs_display,plane_offset,codes, ...
        main_xlim,~,~] = get_tuner_state_plot_data( ...
        activity,data_metrics,sampling_rate,p,tuner_fig);

    if isempty(combined_state) || isempty(display_ids)
        text(ax,0.5,0.5,'Etats indisponibles', ...
            'Units','normalized','HorizontalAlignment','center', ...
            'VerticalAlignment','middle');
        axis(ax,'off');
        return;
    end

    % ============================================================
    % ETAT MOYEN DE LA POPULATION
    %
    % Convention :
    %   -1 = silence
    %    0 = activite basale
    %   +1 = activite soutenue
    %
    % Les frames invalides (-2) sont exclues de la moyenne.
    % ============================================================
    state_population = combined_state(display_ids,:);
    state_numeric = nan(size(state_population));

    state_numeric(state_population==codes.silent) = -1;
    state_numeric(state_population==codes.basal) = 0;
    state_numeric(state_population==codes.sustained) = 1;

    n_valid = sum(isfinite(state_numeric),1);
    mean_state = mean(state_numeric,1,'omitnan');
    mean_state(n_valid==0) = NaN;

    nFrames = numel(mean_state);
    if nFrames<1 || ~any(isfinite(mean_state))
        text(ax,0.5,0.5,'Aucun etat valide', ...
            'Units','normalized','HorizontalAlignment','center', ...
            'VerticalAlignment','middle');
        axis(ax,'off');
        return;
    end

    t = plane_offset + (0:nFrames-1)./fs_display;
    valid_plot = isfinite(mean_state) & isfinite(t);

    state_colors = get_tuner_state_colors();

    hold(ax,'on');

    % Tracer seulement les points valides dans une seule ligne. Cela relie
    % visuellement les deux bords des bad frames au lieu de creer de grosses
    % coupures, sans utiliser les frames invalides dans le calcul de la moyenne.
    plot(ax,t(valid_plot),mean_state(valid_plot),'-', ...
        'Color',[0.10 0.10 0.10], ...
        'LineWidth',1.8, ...
        'HitTest','off','PickableParts','none');

    % Repères des trois états.
    yline(ax,-1,'-', ...
        'Color',state_colors.silent, ...
        'LineWidth',0.8, ...
        'HandleVisibility','off');
    yline(ax,0,'-', ...
        'Color',[0.55 0.55 0.55], ...
        'LineWidth',0.8, ...
        'HandleVisibility','off');
    yline(ax,1,'-', ...
        'Color',state_colors.sustained, ...
        'LineWidth',0.8, ...
        'HandleVisibility','off');

    % Fixer Y avant les patches pour qu'ils couvrent toute la hauteur.
    ylim(ax,[-1.08 1.08]);

    % Les bad frames restent explicitement visibles en fond : la courbe est
    % reliee pour la lisibilite, mais aucune valeur invalide n'entre dans la
    % moyenne.
    if isappdata(tuner_fig,'bad_segs_time')
        bad_time = getappdata(tuner_fig,'bad_segs_time');
        if ~isempty(bad_time)
            hBad = create_badframe_patch(ax,bad_time);
            if ~isempty(hBad) && isgraphics(hBad)
                set(hBad,'HitTest','off','PickableParts','none', ...
                    'HandleVisibility','off');
                uistack(hBad,'bottom');
            end
        end
    end

    hold(ax,'off');

    set(ax,'YTick',[-1 0 1], ...
        'YTickLabel',{'-1  Silence','0  Basal','+1  Soutenu'}, ...
        'TickLabelInterpreter','none');
    ylabel(ax,'Etat moyen');
    title(ax,'Etat moyen de la population au cours du temps', ...
        'Interpreter','none');
    box(ax,'on');
    set(ax,'XTickLabel',[]);

    if numel(main_xlim)==2 && all(isfinite(main_xlim)) && diff(main_xlim)>0
        xlim(ax,main_xlim);
    end

    set(ax,'ButtonDownFcn', ...
        @(~,~) start_metrics_cursor_drag( ...
            tuner_fig,ancestor(ax,'figure'),ax));
end

function plot_tuner_state_raster( ...
        ax,activity,data_metrics,sampling_rate,p,tuner_fig)
    cla(ax);
    axis(ax,'on');
    [combined_state,Raster_display,display_ids,fs_display,plane_offset, ...
        codes,main_xlim,main_ylim,main_title] = ...
        get_tuner_state_plot_data( ...
        activity,data_metrics,sampling_rate,p,tuner_fig);
    if isempty(Raster_display) || isempty(combined_state)
        text(ax,0.5,0.5,'Raster indisponible', ...
            'Units','normalized','HorizontalAlignment','center', ...
            'VerticalAlignment','middle');
        axis(ax,'off');
        return;
    end
    nFramesDisplay = size(Raster_display,2);
    nDisplay = numel(display_ids);
    results_fig = ancestor(ax,'figure');
    if ~isempty(results_fig) && isgraphics(results_fig,'figure')
        setappdata(results_fig,'metrics_raster_display_ids', ...
            round(double(display_ids(:))));
    end
    state_visible = combined_state(display_ids,:);
    state_colors = get_tuner_state_colors();
    hold(ax,'on');
    if nDisplay>0 && nFramesDisplay>0
        [rank,frame] = find(Raster_display(display_ids,:));
        if ~isempty(frame)
            state_at_peak = state_visible( ...
                sub2ind(size(state_visible),rank,frame));
            % Les marques du raster sont ELLES-MEMES colorees selon l'etat.
            % Aucun aplat colore n'est dessine derriere le raster.
            plot_state_colored_raster_marks( ...
                ax,rank,frame,state_at_peak,codes.invalid, ...
                fs_display,plane_offset,state_colors.invalid,1.15);
            plot_state_colored_raster_marks( ...
                ax,rank,frame,state_at_peak,codes.basal, ...
                fs_display,plane_offset,state_colors.basal,1.35);
            plot_state_colored_raster_marks( ...
                ax,rank,frame,state_at_peak,codes.silent, ...
                fs_display,plane_offset,state_colors.silent,1.55);
            plot_state_colored_raster_marks( ...
                ax,rank,frame,state_at_peak,codes.sustained, ...
                fs_display,plane_offset,state_colors.sustained,1.70);
        end
    end
    % Reprendre les zones temporelles du raster principal, toujours derriere
    % les marques colorees.
    if isappdata(tuner_fig,'bad_segs_time')
        bad_time = getappdata(tuner_fig,'bad_segs_time');
        if ~isempty(bad_time)
            hBad = create_badframe_patch(ax,bad_time);
            if ~isempty(hBad) && isgraphics(hBad)
                set(hBad,'HitTest','off','PickableParts','none');
                uistack(hBad,'bottom');
            end
        end
    end
    if isappdata(tuner_fig,'stim_segs_time')
        stim_time = getappdata(tuner_fig,'stim_segs_time');
        if ~isempty(stim_time)
            hStim = create_stim_patch(ax,stim_time);
            if ~isempty(hStim) && isgraphics(hStim)
                set(hStim,'HitTest','off','PickableParts','none');
                uistack(hStim,'bottom');
            end
        end
    end
    if nDisplay>0
        ylim(ax,[0.5 nDisplay+0.5]);
        ticks = unique(round(linspace(1,nDisplay,min(8,nDisplay))));
        set(ax,'YTick',ticks, ...
            'YTickLabel',cellstr(num2str(ticks(:))), ...
            'YDir','reverse','TickLabelInterpreter','none');
    else
        ylim(ax,[0.5 1.5]);
        set(ax,'YTick',[],'YDir','reverse');
    end
    t_end = plane_offset + max(0,nFramesDisplay-1)/fs_display;
    if nFramesDisplay>1
        xlim(ax,[0 t_end]);
    else
        xlim(ax,[0 max(1/fs_display,t_end+1/fs_display)]);
    end
    ylabel(ax,'Rang cellule');
    xlabel(ax,'Time (s)');
    box(ax,'on');
    % Afficher explicitement les graduations temporelles sur le raster.
    set(ax,'XTickMode','auto','XTickLabelMode','auto');
    % Un etat silencieux ne contient, par definition, aucun pic a colorer.
    % Le raster code donc uniquement les pics basaux et soutenus ; le silence
    % reste visible dans la courbe de proportion et dans la trace individuelle.
    hBasal = line(ax,nan,nan,'Color',state_colors.basal, ...
        'LineWidth',2,'DisplayName','Pic basal');
    hSustained = line(ax,nan,nan,'Color',state_colors.sustained, ...
        'LineWidth',2,'DisplayName','Pic en activite soutenue');
    legend(ax,[hBasal hSustained], ...
        'Location','northeast','Interpreter','none');
    if isempty(main_title)
        title(ax,'Raster des pics colore directement selon l''etat', ...
            'Interpreter','none');
    else
        if iscell(main_title)
            main_title = strjoin(string(main_title),' ');
        end
        title(ax,sprintf('%s | pics colores selon l''etat', ...
            char(string(main_title))),'Interpreter','none');
    end
    if numel(main_xlim)==2 && all(isfinite(main_xlim)) && diff(main_xlim)>0
        xlim(ax,main_xlim);
    end
    if numel(main_ylim)==2 && all(isfinite(main_ylim)) && diff(main_ylim)>0
        ylim(ax,main_ylim);
    end
    set(ax,'ButtonDownFcn', ...
        @(~,~) start_metrics_cursor_drag( ...
            tuner_fig,ancestor(ax,'figure'),ax));
    hold(ax,'off');
end

function plot_tuner_state_trace( ...
        ax,activity,data_metrics,sampling_rate,p,tuner_fig)
    % IMPORTANT : cet axe est lie en X au raster et a la courbe d'etat.
    % Un simple cla() avec XLimMode='auto', ou un xlim() applique ici,
    % propage les nouvelles limites a TOUS les axes lies. C'etait la raison
    % pour laquelle le raster semblait etre mis a jour a chaque changement
    % de cellule alors que son contenu n'etait pas retrace.
    %
    % Conserver donc strictement la fenetre X existante et la verrouiller
    % avant d'effacer uniquement le panneau de la cellule courante.
    trace_xlim = [];
    if ~isempty(ax) && isgraphics(ax,'axes')
        trace_xlim = xlim(ax);
        if numel(trace_xlim)==2 && all(isfinite(trace_xlim)) && ...
                diff(trace_xlim)>0
            set(ax,'XLimMode','manual');
        else
            trace_xlim = [];
        end
    end

    % IMPORTANT : les segments colores de la trace sont crees avec
    % HandleVisibility='off'. Un simple cla(ax) ne les supprime donc pas
    % tous et les traces des cellules precedentes peuvent rester affichees
    % puis se superposer a la nouvelle cellule. Supprimer explicitement
    % TOUS les enfants de l'axe sans resetter l'axe (pour conserver le
    % linkaxes et les proprietes de synchronisation).
    try
        legend(ax,'off');
    catch
    end
    old_children = allchild(ax);
    if ~isempty(old_children)
        delete(old_children);
    end

    if ~isempty(trace_xlim)
        set(ax,'XLim',trace_xlim,'XLimMode','manual');
    end
    axis(ax,'on');
    [combined_state,~,~,fs_display,plane_offset,codes,~,~,~] = ...
        get_tuner_state_plot_data( ...
        activity,data_metrics,sampling_rate,p,tuner_fig);
    if isempty(tuner_fig) || ~ishghandle(tuner_fig) || ...
            ~isappdata(tuner_fig,'DF_sg') || ...
            ~isappdata(tuner_fig,'cell_id')
        text(ax,0.5,0.5,'Trace de la cellule indisponible', ...
            'Units','normalized','HorizontalAlignment','center', ...
            'VerticalAlignment','middle');
        axis(ax,'off');
        return;
    end
    DF = getappdata(tuner_fig,'DF_sg');
    cid = getappdata(tuner_fig,'cell_id');
    if isempty(DF) || ~ismatrix(DF) || isempty(cid) || ...
            ~isscalar(cid) || ~isfinite(double(cid))
        text(ax,0.5,0.5,'Trace de la cellule indisponible', ...
            'Units','normalized','HorizontalAlignment','center', ...
            'VerticalAlignment','middle');
        axis(ax,'off');
        return;
    end
    cid = round(double(cid));
    if cid<1 || cid>size(DF,1)
        text(ax,0.5,0.5,'Cellule courante hors limites', ...
            'Units','normalized','HorizontalAlignment','center');
        axis(ax,'off');
        return;
    end
    nFrames = size(DF,2);
    if ~isempty(combined_state)
        nFrames = min(nFrames,size(combined_state,2));
    end
    if nFrames<1
        text(ax,0.5,0.5,'Trace vide', ...
            'Units','normalized','HorizontalAlignment','center');
        axis(ax,'off');
        return;
    end
    y = tuner_display_trace(DF(cid,:),getappdata(tuner_fig,'opts'));
    y = y(1:nFrames);
    t = plane_offset + (0:nFrames-1)./fs_display;
    state_colors = get_tuner_state_colors();
    hold(ax,'on');
    plot(ax,t,y,'-','Color',[0.78 0.78 0.78], ...
        'LineWidth',0.8,'HitTest','off','PickableParts','none');
    has_state = false;
    state_row = [];
    if ~isempty(combined_state) && cid<=size(combined_state,1)
        state_row = combined_state(cid,1:nFrames);
        has_state = any(state_row==codes.silent | ...
            state_row==codes.basal | state_row==codes.sustained);
    end
    if has_state
        plot_state_trace_runs(ax,t,y,state_row,codes.basal, ...
            state_colors.basal,1.35);
        plot_state_trace_runs(ax,t,y,state_row,codes.silent, ...
            state_colors.silent,1.55);
        plot_state_trace_runs(ax,t,y,state_row,codes.sustained, ...
            state_colors.sustained,1.70);
    end

    % ============================================================
    % PICS DE LA CELLULE COURANTE
    %
    % ECHELLE Y DE LA TRACE
    %
    % Ne jamais laisser MATLAB resserrer la figure States autour de
    % 0-1 : utiliser toute l'amplitude de la cellule et, lorsqu'elle est
    % disponible, au moins l'etendue Y de la trace principale du tuner.
    % ============================================================
    trace_ylim = get_tuner_state_trace_ylim(tuner_fig,y);
    if numel(trace_ylim)==2 && all(isfinite(trace_ylim)) && ...
            diff(trace_ylim)>0
        ylim(ax,trace_ylim);
    end

    if isappdata(tuner_fig,'bad_segs_time')
        bad_time = getappdata(tuner_fig,'bad_segs_time');
        if ~isempty(bad_time)
            hBad = create_badframe_patch(ax,bad_time);
            if ~isempty(hBad) && isgraphics(hBad)
                set(hBad,'HitTest','off','PickableParts','none');
                uistack(hBad,'bottom');
            end
        end
    end
    if isappdata(tuner_fig,'stim_segs_time')
        stim_time = getappdata(tuner_fig,'stim_segs_time');
        if ~isempty(stim_time)
            hStim = create_stim_patch(ax,stim_time);
            if ~isempty(hStim) && isgraphics(hStim)
                set(hStim,'HitTest','off','PickableParts','none');
                uistack(hStim,'bottom');
            end
        end
    end
    % Legende des couleurs de la trace. Les handles sont uniquement
    % destines a la legende afin de ne pas dupliquer les donnees tracees.
    if has_state
        hTraceBasal = line(ax,nan,nan, ...
            'Color',state_colors.basal,'LineWidth',1.8, ...
            'DisplayName','Basal');
        hTraceSilent = line(ax,nan,nan, ...
            'Color',state_colors.silent,'LineWidth',1.8, ...
            'DisplayName','Silence');
        hTraceSustained = line(ax,nan,nan, ...
            'Color',state_colors.sustained,'LineWidth',1.8, ...
            'DisplayName','Activité soutenue');
        legend(ax,[hTraceBasal hTraceSilent hTraceSustained], ...
            'Location','northeast','Interpreter','none');
    else
        legend(ax,'off');
    end

    hold(ax,'off');
    xlabel(ax,'Time (s)');
    ylabel(ax,'\DeltaF/F (SavGol)');
    if has_state
        title(ax,sprintf('Cellule courante %d | trace coloree selon l''etat',cid), ...
            'Interpreter','none');
    else
        title(ax,sprintf('Cellule courante %d | etat indisponible',cid), ...
            'Interpreter','none');
    end
    box(ax,'on');
    % Ne PAS modifier XLim ici : ax est lie au raster. La fenetre X a ete
    % conservee avant le cla() et doit rester strictement inchangée lors de
    % la navigation entre cellules.
    if ~isempty(trace_xlim)
        set(ax,'XLim',trace_xlim,'XLimMode','manual');
    end
    set(ax,'ButtonDownFcn', ...
        @(~,~) start_metrics_cursor_drag( ...
            tuner_fig,ancestor(ax,'figure'),ax));
end

function target_ylim = get_tuner_state_trace_ylim(tuner_fig,y)
    target_ylim = [];

    y = double(y(:));
    finite_y = y(isfinite(y));

    % Etendue complete de la cellule affichee.
    if ~isempty(finite_y)
        y_min = min(finite_y);
        y_max = max(finite_y);

        if y_max>y_min
            pad = 0.08*(y_max-y_min);
        else
            pad = max(0.1,0.08*max(1,abs(y_max)));
        end
        target_ylim = [y_min-pad y_max+pad];
    end

    % Reprendre egalement l'echelle visible du tuner principal. Utiliser
    % l'union des deux plages garantit que la trace complementaire ne coupe
    % jamais les grands transitoires, meme si l'autoscale local etait trop
    % serre.
    if ~isempty(tuner_fig) && ishghandle(tuner_fig) && ...
            isappdata(tuner_fig,'ax1')
        axMainTrace = getappdata(tuner_fig,'ax1');
        if ~isempty(axMainTrace) && isgraphics(axMainTrace,'axes')
            main_ylim = ylim(axMainTrace);
            if numel(main_ylim)==2 && all(isfinite(main_ylim)) && ...
                    diff(main_ylim)>0
                if isempty(target_ylim)
                    target_ylim = main_ylim;
                else
                    target_ylim = [ ...
                        min(target_ylim(1),main_ylim(1)), ...
                        max(target_ylim(2),main_ylim(2))];
                end
            end
        end
    end

    if isempty(target_ylim)
        target_ylim = [-0.1 1];
    end
end

function [combined_state,Raster_display,display_ids,fs_display, ...
        plane_offset,codes,main_xlim,main_ylim,main_title] = ...
        get_tuner_state_plot_data( ...
        activity,data_metrics,sampling_rate,p,tuner_fig)
    combined_state = [];
    Raster_display = [];
    display_ids = [];
    main_xlim = [];
    main_ylim = [];
    main_title = '';
    fs_display = double(sampling_rate);
    if ~isscalar(fs_display) || ~isfinite(fs_display) || fs_display<=0
        fs_display = 1;
    end
    plane_offset = 0;
    codes = struct('invalid',int8(-2),'silent',int8(-1), ...
        'basal',int8(0),'sustained',int8(1));
    if isstruct(activity) && isfield(activity,'state_codes') && ...
            isstruct(activity.state_codes)
        names = fieldnames(codes);
        for kk = 1:numel(names)
            fn = names{kk};
            if isfield(activity.state_codes,fn) && ...
                    isscalar(activity.state_codes.(fn))
                codes.(fn) = int8(activity.state_codes.(fn));
            end
        end
    end
    if isempty(tuner_fig) || ~ishghandle(tuner_fig) || ...
            ~isappdata(tuner_fig,'Raster_saved')
        return;
    end
    Raster_display = getappdata(tuner_fig,'Raster_saved');
    if isempty(Raster_display) || ~ismatrix(Raster_display)
        Raster_display = [];
        return;
    end
    Raster_display = logical(Raster_display);
    nCombined = size(Raster_display,1);
    nFramesDisplay = size(Raster_display,2);
    display_ids = (1:nCombined).';
    if isappdata(tuner_fig,'raster_display_original_ids')
        ids = round(double(getappdata( ...
            tuner_fig,'raster_display_original_ids')));
        ids = unique(ids(:),'stable');
        ids = ids(isfinite(ids) & ids>=1 & ids<=nCombined);
        if ~isempty(ids)
            display_ids = ids;
        end
    end
    if isappdata(tuner_fig,'fs_plane')
        value = double(getappdata(tuner_fig,'fs_plane'));
        if isscalar(value) && isfinite(value) && value>0
            fs_display = value;
        end
    end
    if isappdata(tuner_fig,'plane') && isappdata(tuner_fig,'fs_motion')
        plane_value = double(getappdata(tuner_fig,'plane'));
        fs_motion_value = double(getappdata(tuner_fig,'fs_motion'));
        if isscalar(plane_value) && isfinite(plane_value) && ...
                isscalar(fs_motion_value) && isfinite(fs_motion_value) && ...
                fs_motion_value>0
            plane_offset = (plane_value-1)/fs_motion_value;
        end
    end
    combined_state = repmat(codes.invalid,nCombined,nFramesDisplay);
    nFramesStateAvailable = 0;
    branches = {'gcamp_plane','electroporated_plane'};
    for b = 1:numel(branches)
        branch = branches{b};
        if ~isstruct(activity) || ~isfield(activity,branch) || ...
                ~isstruct(activity.(branch)) || ...
                ~isfield(activity.(branch),'activity')
            continue;
        end
        A = activity.(branch).activity;
        if ~isstruct(A) || ~isfield(A,'state_matrix_by_plane') || ...
                ~iscell(A.state_matrix_by_plane) || ...
                numel(A.state_matrix_by_plane)<p || ...
                isempty(A.state_matrix_by_plane{p})
            continue;
        end
        state_matrix = int8(A.state_matrix_by_plane{p});
        nFramesStateAvailable = max( ...
            nFramesStateAvailable,size(state_matrix,2));
        source_ids = get_metrics_source_cell_ids(data_metrics,branch,p);
        if isempty(source_ids)
            continue;
        end
        nRows = min(size(state_matrix,1),numel(source_ids));
        nFrames = min(size(state_matrix,2),nFramesDisplay);
        for row = 1:nRows
            cid = source_ids(row);
            if isfinite(cid) && cid>=1 && cid<=nCombined && nFrames>0
                combined_state(cid,1:nFrames) = state_matrix(row,1:nFrames);
            end
        end
    end
    % IMPORTANT : si les mesures ont ete calculees avant la premiere
    % stimulation, state_matrix est volontairement plus courte que
    % Raster_saved / DF_sg. La figure States ne doit alors jamais afficher
    % la partie post-stimulation comme si elle avait ete analysee.
    if nFramesStateAvailable > 0 && nFramesStateAvailable < nFramesDisplay
        nFramesDisplay = nFramesStateAvailable;
        Raster_display = Raster_display(:,1:nFramesDisplay);
        combined_state = combined_state(:,1:nFramesDisplay);
    end

    if isappdata(tuner_fig,'axRaster')
        axMain = getappdata(tuner_fig,'axRaster');
        if ~isempty(axMain) && isgraphics(axMain,'axes')
            main_xlim = xlim(axMain);
            main_ylim = ylim(axMain);
            hTitle = get(axMain,'Title');
            if ~isempty(hTitle) && isgraphics(hTitle)
                main_title = get(hTitle,'String');
            end
        end
    end

    % Limiter la fenetre X a la portion effectivement analysee. Cela evite
    % les grands espaces vides lorsque include_stims_metrics == false.
    if nFramesDisplay > 0
        analysis_xlim = [plane_offset, ...
            plane_offset + max(0,nFramesDisplay-1)/fs_display];
        if numel(main_xlim)==2 && all(isfinite(main_xlim)) && ...
                diff(main_xlim)>0
            clipped_xlim = [max(main_xlim(1),analysis_xlim(1)), ...
                min(main_xlim(2),analysis_xlim(2))];
            if diff(clipped_xlim)>0
                main_xlim = clipped_xlim;
            else
                main_xlim = analysis_xlim;
            end
        else
            main_xlim = analysis_xlim;
        end
    end
end

function state_colors = get_tuner_state_colors()
    % Palette des etats :
    %   silence = bleu ; basal = gris/noir ; soutenu = rouge.
    state_colors = struct( ...
        'silent',[0.15 0.45 0.85], ...
        'basal',[0.20 0.20 0.20], ...
        'sustained',[0.90 0.05 0.05], ...
        'invalid',[0.72 0.72 0.72]);
end

function plot_state_colored_raster_marks( ...
        ax,rank,frame,state_at_peak,state_code,fs,plane_offset, ...
        line_color,line_width)
    mask = state_at_peak==state_code;
    if ~any(mask)
        return;
    end
    frame_state = frame(mask);
    rank_state = rank(mask);
    t = plane_offset + (double(frame_state(:)')-1)./fs;
    y = double(rank_state(:)');
    xp = reshape([t;t;nan(size(t))],[],1);
    yp = reshape([y-0.46;y+0.46;nan(size(y))],[],1);
    line(ax,xp,yp,'Color',line_color,'LineWidth',line_width, ...
        'HitTest','off','PickableParts','none','HandleVisibility','off');
end

function plot_state_trace_runs( ...
        ax,t,y,state_row,state_code,line_color,line_width)
    if isempty(state_row) || isempty(t) || isempty(y)
        return;
    end
    n = min([numel(t),numel(y),numel(state_row)]);
    t = t(1:n);
    y = y(1:n);
    state_row = state_row(1:n);
    mask = state_row==state_code & isfinite(t) & isfinite(y);
    if ~any(mask)
        return;
    end
    d = diff([false mask false]);
    starts = find(d==1);
    ends = find(d==-1)-1;
    for k = 1:numel(starts)
        idx = starts(k):ends(k);
        if numel(idx)==1
            plot(ax,t(idx),y(idx),'.', ...
                'Color',line_color,'MarkerSize',8, ...
                'HitTest','off','PickableParts','none', ...
                'HandleVisibility','off');
        else
            plot(ax,t(idx),y(idx),'-', ...
                'Color',line_color,'LineWidth',line_width, ...
                'HitTest','off','PickableParts','none', ...
                'HandleVisibility','off');
        end
    end
end

function plot_metric_histogram_with_current_bin( ...
        ax,values,current_value,title_text,xlabel_text,population_label, ...
        bin_edges)
    cla(ax);
    axis(ax,'on');
    values = double(values(:));
    values = values(isfinite(values));
    if isempty(values)
        text(ax,0.5,0.5,'Aucune valeur disponible', ...
            'Units','normalized','HorizontalAlignment','center', ...
            'VerticalAlignment','middle');
        title(ax,title_text,'Interpreter','none');
        axis(ax,'off');
        return;
    end

    if nargin >= 7 && ~isempty(bin_edges)
        edges = double(bin_edges(:).');
        edges = edges(isfinite(edges));
        edges = unique(edges,'stable');
    else
        [~,edges] = histcounts(values,'BinMethod','auto');
        if numel(edges) < 2
            center = values(1);
            half_width = max(0.5,0.05*max(1,abs(center)));
            edges = [center-half_width center+half_width];
        end
    end
    h = histogram(ax,values,edges);
    hold(ax,'on');

    % Seule la cellule courante est reperee sur l'histogramme.
    if isfinite(current_value)
        edges = h.BinEdges;
        bin_index = find(current_value>=edges(1:end-1) & ...
            current_value<edges(2:end),1,'last');
        if isempty(bin_index) && current_value==edges(end)
            bin_index = numel(edges)-1;
        end
        if ~isempty(bin_index)
            bin_center = mean(edges(bin_index:bin_index+1));
            xline(ax,bin_center,'r-','LineWidth',2.2, ...
                'Label',sprintf('Cellule: %.3g',current_value), ...
                'LabelVerticalAlignment','middle', ...
                'LabelHorizontalAlignment','left');
        end
    else
        text(ax,0.99,0.92,'Aucune valeur pour la cellule courante', ...
            'Units','normalized','HorizontalAlignment','right', ...
            'VerticalAlignment','top','Color',[0.6 0.1 0.1]);
    end
    hold(ax,'off');
    xlabel(ax,xlabel_text);
    ylabel(ax,'Nombre de cellules');
    title(ax,sprintf('%s | %s',title_text,population_label), ...
        'Interpreter','none');
    box(ax,'off');
end

function [Race,sce_intervals_frames] = ...
    build_tuner_cluster_race_from_sce_view(view,synchronous_frames)
    % Construit Race [cellules x SCEs] a partir de la sortie de
    % compute_tuner_sce_metrics. Chaque colonne correspond a UNE SCE et
    % indique quelles cellules possedent au moins un pic appartenant a cette
    % synchronie.
    Race = false(0,0);
    sce_intervals_frames = zeros(0,2);
    if ~isstruct(view) || ~isfield(view,'Raster') || ...
            ~isfield(view,'sce_event_mask')
        return;
    end
    Raster = logical(view.Raster);
    sce_event_mask = logical(view.sce_event_mask);
    if isempty(Raster) || ~isequal(size(Raster),size(sce_event_mask))
        return;
    end
    [nCells,nFrames] = size(Raster);
    if nCells<1 || nFrames<1
        return;
    end

    % Si compute_tuner_sce_metrics fournit deja des intervalles, les
    % reutiliser. Sinon, reconstruire les episodes a partir des frames SCE.
    interval_fields = { ...
        'sce_intervals_frames','sce_intervals','SCE_intervals', ...
        'event_intervals_frames'};
    for k = 1:numel(interval_fields)
        fn = interval_fields{k};
        if isfield(view,fn) && isnumeric(view.(fn)) && ...
                size(view.(fn),2)>=2 && ~isempty(view.(fn))
            candidate = double(view.(fn)(:,1:2));
            candidate = candidate(all(isfinite(candidate),2),:);
            if ~isempty(candidate)
                candidate = round(candidate);
                candidate(:,1) = max(1,min(nFrames,candidate(:,1)));
                candidate(:,2) = max(1,min(nFrames,candidate(:,2)));
                swap = candidate(:,1)>candidate(:,2);
                candidate(swap,:) = candidate(swap,[2 1]);
                sce_intervals_frames = sortrows(candidate,[1 2]);
                break;
            end
        end
    end

    if isempty(sce_intervals_frames)
        sce_time_mask = false(1,nFrames);
        mask_fields = { ...
            'sce_frame_mask','sce_mask','sce_frames_mask', ...
            'is_sce','sce_detection_mask'};
        for k = 1:numel(mask_fields)
            fn = mask_fields{k};
            if isfield(view,fn)
                value = view.(fn);
                if isvector(value) && numel(value)==nFrames
                    sce_time_mask = logical(value(:).');
                    break;
                end
            end
        end
        if ~any(sce_time_mask)
            % Fallback robuste : les colonnes contenant au moins un pic
            % marque comme appartenant a une SCE.
            sce_time_mask = any(sce_event_mask,1);
        end
        transitions = diff([false sce_time_mask false]);
        starts = find(transitions==1);
        ends = find(transitions==-1)-1;
        sce_intervals_frames = [starts(:) ends(:)];

        % sce_event_mask peut ne marquer que les pics et donc contenir de
        % petits trous au sein d'une meme synchronie. Fusionner les blocs
        % separes de moins d'une fenetre de synchronie.
        if nargin < 2 || isempty(synchronous_frames) || ...
                ~isscalar(synchronous_frames) || ...
                ~isfinite(double(synchronous_frames))
            synchronous_frames = 1;
        end
        max_gap = max(1,round(double(synchronous_frames)));
        if ~isempty(sce_intervals_frames)
            merged = sce_intervals_frames(1,:);
            for k = 2:size(sce_intervals_frames,1)
                gap = sce_intervals_frames(k,1)-merged(end,2)-1;
                if gap <= max_gap
                    merged(end,2) = max( ...
                        merged(end,2),sce_intervals_frames(k,2));
                else
                    merged(end+1,:) = sce_intervals_frames(k,:); %#ok<AGROW>
                end
            end
            sce_intervals_frames = merged;
        end
    end

    if isempty(sce_intervals_frames)
        Race = false(nCells,0);
        return;
    end

    % Si une Race explicite est deja fournie par le calcul SCE et qu'elle
    % correspond exactement aux intervalles retrouves, la reutiliser.
    direct_race = [];
    race_fields = {'Race','race','sce_race'};
    for k = 1:numel(race_fields)
        fn = race_fields{k};
        if isfield(view,fn) && ...
                (isnumeric(view.(fn)) || islogical(view.(fn))) && ...
                size(view.(fn),1)==nCells && ...
                size(view.(fn),2)==size(sce_intervals_frames,1)
            direct_race = logical(view.(fn));
            break;
        end
    end

    if ~isempty(direct_race)
        Race = direct_race;
    else
        Race = false(nCells,size(sce_intervals_frames,1));
        for j = 1:size(sce_intervals_frames,1)
            a = max(1,min(nFrames,round(sce_intervals_frames(j,1))));
            b = max(1,min(nFrames,round(sce_intervals_frames(j,2))));
            if a>b
                tmp=a; a=b; b=tmp;
            end
            participating = any(sce_event_mask(:,a:b),2);
            % Fallback : si l'event mask ne contient rien dans l'intervalle,
            % utiliser les pics Raster de la meme fenetre.
            if ~any(participating)
                participating = any(Raster(:,a:b),2);
            end
            Race(:,j) = participating;
            sce_intervals_frames(j,:) = [a b];
        end
    end

    % Retirer les pseudo-SCEs sans aucune cellule participante.
    keep = any(Race,1);
    Race = Race(:,keep);
    sce_intervals_frames = sce_intervals_frames(keep,:);
end

function plot_tuner_clusters_panels( ...
        axStability,axRaster,axActive,axNull, ...
        activity,sampling_rate,tuner_fig)
    cla(axStability);
    cla(axRaster);
    cla(axActive);
    cla(axNull);
    axis(axStability,'on');
    axis(axRaster,'on');
    axis(axActive,'on');
    axis(axNull,'on');

    if ~isstruct(activity) || ~isfield(activity,'cluster_metrics') || ...
            ~isstruct(activity.cluster_metrics)
        text(axRaster,0.5,0.5,'Clustering indisponible', ...
            'Units','normalized','HorizontalAlignment','center');
        axis(axStability,'off');
        axis(axRaster,'off');
        axis(axActive,'off');
        axis(axNull,'off');
        return;
    end
    C = activity.cluster_metrics;
    if ~isfield(C,'Raster') || isempty(C.Raster)
        text(axRaster,0.5,0.5,'Raster indisponible', ...
            'Units','normalized','HorizontalAlignment','center');
        axis(axStability,'off');
        axis(axRaster,'off');
        axis(axActive,'off');
        axis(axNull,'off');
        return;
    end

    Raster = logical(C.Raster);
    [nCells,nFrames] = size(Raster);
    if nCells<1 || nFrames<1
        text(axRaster,0.5,0.5,'Population vide', ...
            'Units','normalized','HorizontalAlignment','center');
        axis(axStability,'off');
        axis(axRaster,'off');
        axis(axActive,'off');
        axis(axNull,'off');
        return;
    end

    fs_display = double(sampling_rate);
    if nargin>=7 && ~isempty(tuner_fig) && ishghandle(tuner_fig) && ...
            isappdata(tuner_fig,'fs_plane')
        value = double(getappdata(tuner_fig,'fs_plane'));
        if isscalar(value) && isfinite(value) && value>0
            fs_display = value;
        end
    end
    if ~isscalar(fs_display) || ~isfinite(fs_display) || fs_display<=0
        fs_display = 1;
    end

    plane_offset = 0;
    if nargin>=7 && ~isempty(tuner_fig) && ishghandle(tuner_fig) && ...
            isappdata(tuner_fig,'plane') && isappdata(tuner_fig,'fs_motion')
        plane_value = double(getappdata(tuner_fig,'plane'));
        fs_motion_value = double(getappdata(tuner_fig,'fs_motion'));
        if isscalar(plane_value) && isfinite(plane_value) && ...
                isscalar(fs_motion_value) && isfinite(fs_motion_value) && ...
                fs_motion_value>0
            plane_offset = (plane_value-1)/fs_motion_value;
        end
    end

    source_ids = (1:nCells).';
    if isfield(C,'source_cell_ids') && numel(C.source_cell_ids)==nCells
        source_ids = round(double(C.source_cell_ids(:)));
    end

    % Reprendre l'ordre du raster principal.
    display_ids = source_ids(:).';
    main_xlim = [];
    main_ylim = [];
    if nargin>=7 && ~isempty(tuner_fig) && ishghandle(tuner_fig)
        if isappdata(tuner_fig,'raster_display_original_ids')
            ids = getappdata(tuner_fig,'raster_display_original_ids');
            if isnumeric(ids) && ~isempty(ids)
                ids = round(double(ids(:).'));
                display_ids = ids(ismember(ids,source_ids));
            end
        end
        if isappdata(tuner_fig,'axRaster')
            axMain = getappdata(tuner_fig,'axRaster');
            if ~isempty(axMain) && isgraphics(axMain,'axes')
                main_xlim = xlim(axMain);
                main_ylim = ylim(axMain);
            end
        end
    end
    if isempty(display_ids)
        display_ids = source_ids(:).';
    end
    [visible_ok,source_row_for_display] = ismember(display_ids,source_ids);
    display_ids = display_ids(visible_ok);
    source_row_for_display = source_row_for_display(visible_ok);
    nDisplay = numel(display_ids);
    results_fig = ancestor(axRaster,'figure');
    if ~isempty(results_fig) && isgraphics(results_fig,'figure')
        setappdata(results_fig,'metrics_raster_display_ids', ...
            round(double(display_ids(:))));
    end

    intervals = zeros(0,2);
    if isfield(C,'event_intervals_frames') && ...
            isnumeric(C.event_intervals_frames)
        intervals = round(double(C.event_intervals_frames));
    end
    Race = false(nCells,0);
    if isfield(C,'Race') && (isnumeric(C.Race) || islogical(C.Race))
        Race = logical(C.Race);
    end
    IDX2 = [];
    if isfield(C,'IDX2') && isnumeric(C.IDX2)
        IDX2 = round(double(C.IDX2(:).'));
    end
    NClOK = 0;
    if isfield(C,'NClOK') && isscalar(C.NClOK) && ...
            isfinite(double(C.NClOK))
        NClOK = max(0,round(double(C.NClOK)));
    end
    NCl = 0;
    if isfield(C,'NCl') && isscalar(C.NCl) && isfinite(double(C.NCl))
        NCl = max(0,round(double(C.NCl)));
    elseif ~isempty(IDX2)
        NCl = max(IDX2);
    end
    cluster_colors = lines(max(1,NClOK));

    % =====================================================================
    % Panneau 1 : stabilite des clusters
    % =====================================================================
    hold(axStability,'on');
    sCl = [];
    if isfield(C,'sCl') && isnumeric(C.sCl)
        sCl = double(C.sCl(:).');
    end
    sig_thr = NaN;
    if isfield(C,'significance_threshold') && ...
            isscalar(C.significance_threshold)
        sig_thr = double(C.significance_threshold);
    end
    if isempty(sCl)
        text(axStability,0.5,0.5, ...
            sprintf('%d evenement(s) d''assemblee detecte(s) | clustering insuffisant', ...
            size(Race,2)), ...
            'Units','normalized','HorizontalAlignment','center', ...
            'VerticalAlignment','middle');
        set(axStability,'XTick',[],'YTick',[]);
    else
        hBar = bar(axStability,1:numel(sCl),sCl,0.72, ...
            'FaceColor','flat','EdgeColor','none');
        colors = repmat([0.68 0.68 0.68],numel(sCl),1);
        for cl = 1:min(NClOK,numel(sCl))
            colors(cl,:) = cluster_colors(cl,:);
        end
        try
            hBar.CData = colors;
        catch
        end
        if isfinite(sig_thr)
            yline(axStability,sig_thr,'r--','LineWidth',1.4, ...
                'Label',sprintf('P%d nul',round(C.significance_percentile)), ...
                'LabelHorizontalAlignment','left');
        end
        xlabel(axStability,'Cluster');
        ylabel(axStability,'Stabilite');
        xlim(axStability,[0.4 numel(sCl)+0.6]);
    end
    title(axStability,sprintf( ...
        'Clustering | %d evenement(s) | %d cluster(s) significatif(s)', ...
        size(Race,2),NClOK),'Interpreter','none');
    box(axStability,'off');
    hold(axStability,'off');

    % =====================================================================
    % Panneau 2 : raster colore par identite du cluster
    % =====================================================================
    hold(axRaster,'on');
    if nDisplay>0
        Raster_display = Raster(source_row_for_display,:);
        [rank_all,frame_all] = find(Raster_display);
        if ~isempty(frame_all)
            t_all = plane_offset + (double(frame_all(:)')-1)./fs_display;
            y_all = double(rank_all(:)');
            xp = reshape([t_all;t_all;nan(size(t_all))],[],1);
            yp = reshape([y_all-0.46;y_all+0.46;nan(size(y_all))],[],1);
            line(axRaster,xp,yp,'Color',[0.18 0.18 0.18], ...
                'LineWidth',1.0,'HitTest','off', ...
                'PickableParts','none','HandleVisibility','off');
        end
    end

    nEvents = min([size(Race,2),size(intervals,1),numel(IDX2)]);
    if NClOK>0 && nEvents>0
        for cl = 1:NClOK
            frames_cluster = zeros(0,1);
            ranks_cluster = zeros(0,1);
            event_ids = find(IDX2(1:nEvents)==cl);
            for jj = 1:numel(event_ids)
                j = event_ids(jj);
                a = max(1,min(nFrames,intervals(j,1)));
                b = max(1,min(nFrames,intervals(j,2)));
                participants = find(Race(:,j));
                if isempty(participants)
                    continue;
                end
                local_mask = Raster(participants,a:b);
                [rr,ff] = find(local_mask);
                if isempty(ff)
                    continue;
                end
                ids = source_ids(participants(rr));
                [is_visible,display_rank] = ismember(ids,display_ids);
                if ~any(is_visible)
                    continue;
                end
                frames_cluster = [frames_cluster; ...
                    a-1+ff(is_visible)]; %#ok<AGROW>
                ranks_cluster = [ranks_cluster; ...
                    display_rank(is_visible)]; %#ok<AGROW>
            end
            if ~isempty(frames_cluster)
                t = plane_offset + ...
                    (double(frames_cluster(:)')-1)./fs_display;
                y = double(ranks_cluster(:)');
                xp = reshape([t;t;nan(size(t))],[],1);
                yp = reshape([y-0.49;y+0.49;nan(size(y))],[],1);
                line(axRaster,xp,yp,'Color',cluster_colors(cl,:), ...
                    'LineWidth',2.5,'HitTest','off', ...
                    'PickableParts','none','HandleVisibility','off');
            end
        end
        for cl = 1:NClOK
            plot(axRaster,nan,nan,'-','Color',cluster_colors(cl,:), ...
                'LineWidth',2.5,'DisplayName',sprintf('Cluster %d',cl));
        end
        legend(axRaster,'show','Location','northeast');
    end

    add_metrics_bad_stim_patches(axRaster,tuner_fig,'clusters_raster');

    if nDisplay>0
        ylim(axRaster,[0.5 nDisplay+0.5]);
        ticks = unique(round(linspace(1,nDisplay,min(8,nDisplay))));
        set(axRaster,'YTick',ticks, ...
            'YTickLabel',cellstr(num2str(ticks(:))), ...
            'YDir','reverse','TickLabelInterpreter','tex');
    else
        ylim(axRaster,[0.5 1.5]);
        set(axRaster,'YTick',[],'YDir','reverse');
    end
    xlabel(axRaster,'Time (s)');
    ylabel(axRaster,'Rang cellule');
    title(axRaster,'Raster des evenements d''assemblees | couleur = cluster', ...
        'Interpreter','none');
    box(axRaster,'on');
    set(axRaster,'ButtonDownFcn', ...
        @(~,~) start_metrics_cursor_drag( ...
            tuner_fig,ancestor(axRaster,'figure'),axRaster));
    hold(axRaster,'off');

    % =====================================================================
    % Panneau 3 : nombre de cellules actives dans la fenetre de tolerance
    % =====================================================================
    hold(axActive,'on');
    active_count = nan(1,nFrames);
    if isfield(C,'active_count') && numel(C.active_count)==nFrames
        active_count = double(C.active_count(:).');
    end
    t = plane_offset + (0:nFrames-1)./fs_display;
    plot(axActive,t,active_count,'k-','LineWidth',1.2, ...
        'DisplayName','Cellules actives');
    threshold_n_cells = NaN;
    if isfield(C,'threshold_n_cells') && isscalar(C.threshold_n_cells)
        threshold_n_cells = double(C.threshold_n_cells);
    end
    if isfinite(threshold_n_cells)
        yline(axActive,threshold_n_cells,'r--','LineWidth',1.4, ...
            'DisplayName',sprintf('Seuil = %d cellules', ...
            round(threshold_n_cells)));
    end

    % Marquer les evenements appartenant aux clusters significatifs.
    if NClOK>0 && nEvents>0
        yl = [0 max([1 active_count(isfinite(active_count)) threshold_n_cells])+1];
        if isempty(yl) || ~all(isfinite(yl)) || yl(2)<=yl(1)
            yl = [0 1];
        end
        for j = 1:nEvents
            cl = IDX2(j);
            if cl<1 || cl>NClOK
                continue;
            end
            a = intervals(j,1);
            b = intervals(j,2);
            xa = plane_offset + (a-1)/fs_display;
            xb = plane_offset + (b-1)/fs_display;
            patch(axActive,[xa xb xb xa], ...
                [yl(1) yl(1) yl(2) yl(2)],cluster_colors(cl,:), ...
                'FaceAlpha',0.10,'EdgeColor','none', ...
                'HitTest','off','PickableParts','none', ...
                'HandleVisibility','off');
        end
        uistack(findobj(axActive,'Type','line'),'top');
    end
    add_metrics_bad_stim_patches(axActive,tuner_fig,'clusters_active');
    xlabel(axActive,'Time (s)');
    ylabel(axActive,'Cellules actives');
    if isfield(C,'coincidence_window_s') && isfinite(C.coincidence_window_s)
        title(axActive,sprintf( ...
            'Detection d''assemblees | fenetre de tolerance %.1f s', ...
            C.coincidence_window_s),'Interpreter','none');
    else
        title(axActive,'Detection d''assemblees','Interpreter','none');
    end
    legend(axActive,'show','Location','northeast');
    box(axActive,'on');
    set(axActive,'ButtonDownFcn', ...
        @(~,~) start_metrics_cursor_drag( ...
            tuner_fig,ancestor(axActive,'figure'),axActive));
    hold(axActive,'off');

    % =====================================================================
    % Panneau 4 : distribution nulle du nombre de cellules actives
    % =====================================================================
    hold(axNull,'on');
    null_values = [];
    null_hist = [];
    if isfield(C,'null_active_count_values') && ...
            isfield(C,'null_active_count_hist')
        null_values = double(C.null_active_count_values(:).');
        null_hist = double(C.null_active_count_hist(:).');
    end
    if ~isempty(null_values) && numel(null_values)==numel(null_hist) && ...
            any(null_hist>0)
        probability = null_hist./sum(null_hist);
        bar(axNull,null_values,probability,1.0, ...
            'FaceColor',[0.72 0.72 0.72],'EdgeColor','none');
        if isfinite(threshold_n_cells)
            xline(axNull,threshold_n_cells,'r--','LineWidth',1.5, ...
                'Label',sprintf('P%d -> %d cellules', ...
                round(C.event_percentile),round(threshold_n_cells)), ...
                'LabelHorizontalAlignment','left');
        end
        xlim(axNull,[max(-0.5,min(null_values)-0.5) ...
            max(1,max(null_values)+0.5)]);
        xlabel(axNull,'Cellules actives dans la fenetre');
        ylabel(axNull,'Probabilite nulle');
    else
        text(axNull,0.5,0.5,'Modele nul indisponible', ...
            'Units','normalized','HorizontalAlignment','center');
        set(axNull,'XTick',[],'YTick',[]);
    end
    title(axNull,'Modele nul de synchronie inter-cellulaire', ...
        'Interpreter','none');
    box(axNull,'off');
    hold(axNull,'off');

    % Fenetre temporelle analysee : borne dure pour le crop pre-stimulation.
    analysis_xlim = [plane_offset, ...
        plane_offset+max(0,nFrames-1)/fs_display];
    if numel(main_xlim)==2 && all(isfinite(main_xlim)) && diff(main_xlim)>0
        clipped = [max(main_xlim(1),analysis_xlim(1)), ...
            min(main_xlim(2),analysis_xlim(2))];
        if diff(clipped)>0
            analysis_xlim = clipped;
        end
    end
    xlim(axRaster,analysis_xlim);
    xlim(axActive,analysis_xlim);

    if numel(main_ylim)==2 && all(isfinite(main_ylim)) && ...
            diff(main_ylim)>0 && nDisplay>0
        clipped_y = [max(0.5,main_ylim(1)), ...
            min(nDisplay+0.5,main_ylim(2))];
        if diff(clipped_y)>0
            ylim(axRaster,clipped_y);
        end
    end
end

function add_metrics_bad_stim_patches(ax,tuner_fig,tag_prefix)
    if isempty(tuner_fig) || ~ishghandle(tuner_fig) || ...
            isempty(ax) || ~isgraphics(ax,'axes')
        return;
    end
    if isappdata(tuner_fig,'bad_segs_time')
        bad_time = getappdata(tuner_fig,'bad_segs_time');
        if ~isempty(bad_time)
            hBad = create_badframe_patch(ax,bad_time);
            if ~isempty(hBad) && isgraphics(hBad)
                set(hBad,'Tag',[tag_prefix '_badframe_patch'], ...
                    'HitTest','off','PickableParts','none', ...
                    'HandleVisibility','off');
                uistack(hBad,'bottom');
            end
        end
    end
    if isappdata(tuner_fig,'stim_segs_time')
        stim_time = getappdata(tuner_fig,'stim_segs_time');
        if ~isempty(stim_time)
            hStim = create_stim_patch(ax,stim_time);
            if ~isempty(hStim) && isgraphics(hStim)
                set(hStim,'Tag',[tag_prefix '_stim_patch'], ...
                    'HitTest','off','PickableParts','none', ...
                    'HandleVisibility','off');
                uistack(hStim,'bottom');
            end
        end
    end
end

function plot_tuner_sce_panels( ...
        axRaster,axActive,axNull,activity,sampling_rate,tuner_fig)
    cla(axRaster);
    cla(axActive);
    cla(axNull);
    axis(axRaster,'on');
    axis(axActive,'on');
    axis(axNull,'on');

    % Meme reference temporelle que le raster principal du tuner.
    plane_offset = 0;
    if nargin >= 6 && ~isempty(tuner_fig) && ishghandle(tuner_fig) && ...
            isappdata(tuner_fig,'plane') && isappdata(tuner_fig,'fs_motion')
        plane_value = double(getappdata(tuner_fig,'plane'));
        fs_motion_value = double(getappdata(tuner_fig,'fs_motion'));
        if isscalar(plane_value) && isfinite(plane_value) && ...
                isscalar(fs_motion_value) && isfinite(fs_motion_value) && ...
                fs_motion_value > 0
            plane_offset = (plane_value-1)/fs_motion_value;
        end
    end

    if ~isstruct(activity) || ~isfield(activity,'sce_view') || ...
            ~isstruct(activity.sce_view)
        text(axRaster,0.5,0.5,'Raster SCE indisponible', ...
            'Units','normalized','HorizontalAlignment','center', ...
            'VerticalAlignment','middle');
        text(axActive,0.5,0.5,'Analyse SCE indisponible', ...
            'Units','normalized','HorizontalAlignment','center', ...
            'VerticalAlignment','middle');
        text(axNull,0.5,0.5,'Modele nul indisponible', ...
            'Units','normalized','HorizontalAlignment','center', ...
            'VerticalAlignment','middle');
        axis(axRaster,'off');
        axis(axActive,'off');
        axis(axNull,'off');
        return;
    end

    view = activity.sce_view;
    required = {'Raster','sce_event_mask','active_count','window_time_s', ...
        'null_median_n_cells','null_percentile_n_cells','threshold_n_cells'};
    for k = 1:numel(required)
        if ~isfield(view,required{k})
            text(axRaster,0.5,0.5,'Raster SCE incomplet', ...
                'Units','normalized','HorizontalAlignment','center');
            text(axActive,0.5,0.5,'Analyse SCE incomplete', ...
                'Units','normalized','HorizontalAlignment','center');
            text(axNull,0.5,0.5,'Modele nul incomplet', ...
                'Units','normalized','HorizontalAlignment','center');
            axis(axRaster,'off');
            axis(axActive,'off');
            axis(axNull,'off');
            return;
        end
    end

    Raster = logical(view.Raster);
    sce_event_mask = logical(view.sce_event_mask);
    if isempty(Raster) || ~isequal(size(Raster),size(sce_event_mask)) || ...
            ~isscalar(sampling_rate) || ~isfinite(sampling_rate) || ...
            sampling_rate <= 0
        text(axRaster,0.5,0.5,'Raster SCE indisponible', ...
            'Units','normalized','HorizontalAlignment','center', ...
            'VerticalAlignment','middle');
        axis(axRaster,'off');
    else
        % IMPORTANT : le raster complementaire ne reconstruit plus son
        % propre ordre. Il reprend exactement le Raster_saved actuellement
        % affiche dans le tuner et exactement raster_display_original_ids.
        % Les evenements SCE sont seulement superposes en rouge apres
        % remappage des lignes SCE vers les IDs originaux du tuner.
        Raster_display = Raster;
        display_ids = (1:size(Raster,1)).';
        fs_display = sampling_rate;
        main_xlim = [];
        main_ylim = [];
        main_title = '';
        if nargin >= 6 && ~isempty(tuner_fig) && ishghandle(tuner_fig)
            if isappdata(tuner_fig,'Raster_saved')
                Raster_saved = getappdata(tuner_fig,'Raster_saved');
                if ~isempty(Raster_saved) && ismatrix(Raster_saved)
                    Raster_display = logical(Raster_saved);

                    % Le raster du tuner peut encore contenir toute
                    % l'acquisition alors que la metrique SCE a ete calculee
                    % sur la portion pre-stimulation. Dans ce cas, conserver
                    % l'ordre du raster principal mais le tronquer au nombre
                    % de frames effectivement analysees.
                    nFramesAnalysis = size(Raster,2);
                    if nFramesAnalysis >= 0 && ...
                            size(Raster_display,2) > nFramesAnalysis
                        Raster_display = ...
                            Raster_display(:,1:nFramesAnalysis);
                    end
                end
            end
            if isappdata(tuner_fig,'raster_display_original_ids')
                ids_live = getappdata(tuner_fig,'raster_display_original_ids');
                ids_live = unique(round(double(ids_live(:))),'stable');
                ids_live = ids_live(ids_live>=1 & ...
                    ids_live<=size(Raster_display,1));
                if ~isempty(ids_live)
                    display_ids = ids_live;
                end
            end
            if isappdata(tuner_fig,'fs_plane')
                fs_live = double(getappdata(tuner_fig,'fs_plane'));
                if isscalar(fs_live) && isfinite(fs_live) && fs_live > 0
                    fs_display = fs_live;
                end
            end
            if isappdata(tuner_fig,'axRaster')
                axMainRaster = getappdata(tuner_fig,'axRaster');
                if ~isempty(axMainRaster) && isgraphics(axMainRaster,'axes')
                    main_xlim = xlim(axMainRaster);
                    main_ylim = ylim(axMainRaster);
                    hTitle = get(axMainRaster,'Title');
                    if ~isempty(hTitle) && isgraphics(hTitle)
                        main_title = get(hTitle,'String');
                    end
                end
            end
        end

        nDisplay = numel(display_ids);
        results_fig = ancestor(axRaster,'figure');
        if ~isempty(results_fig) && isgraphics(results_fig,'figure')
            setappdata(results_fig,'metrics_raster_display_ids', ...
                round(double(display_ids(:))));
        end
        nFramesDisplay = size(Raster_display,2);
        hold(axRaster,'on');
        if nDisplay>0 && nFramesDisplay>0
            % Bloc identique au raster principal : meme matrice, meme ordre,
            % meme offset, meme hauteur de trait et meme epaisseur noire.
            [rank,frame_all] = find(Raster_display(display_ids,:));
            if ~isempty(frame_all)
                t_all = plane_offset + ...
                    (double(frame_all(:)')-1)./fs_display;
                y_all = double(rank(:)');
                xp_all = reshape([t_all;t_all;nan(size(t_all))],[],1);
                yp_all = reshape([y_all-0.46;y_all+0.46; ...
                    nan(size(y_all))],[],1);
                line(axRaster,xp_all,yp_all, ...
                    'Color',[0 0 0],'LineWidth',1.15, ...
                    'HitTest','off','PickableParts','none');
            end
        end

        % Superposition SCE : convertir chaque ligne de sce_event_mask en
        % ID original, puis en rang dans le raster trie du tuner.
        source_ids = (1:size(Raster,1)).';
        if isfield(view,'source_cell_ids') && ...
                numel(view.source_cell_ids)==size(Raster,1)
            source_ids = round(double(view.source_cell_ids(:)));
        end
        [sce_row,frame_sce] = find(sce_event_mask);
        if ~isempty(frame_sce) && ~isempty(display_ids)
            original_sce_ids = source_ids(sce_row);
            [is_visible,display_rank] = ismember(original_sce_ids,display_ids);
            is_visible = is_visible & frame_sce>=1 & ...
                frame_sce<=nFramesDisplay;
            frame_sce = frame_sce(is_visible);
            display_rank = display_rank(is_visible);
            if ~isempty(frame_sce)
                t_sce = plane_offset + ...
                    (double(frame_sce(:)')-1)./fs_display;
                y_sce = double(display_rank(:)');
                xp_sce = reshape([t_sce;t_sce;nan(size(t_sce))],[],1);
                yp_sce = reshape([y_sce-0.49;y_sce+0.49; ...
                    nan(size(y_sce))],[],1);
                line(axRaster,xp_sce,yp_sce, ...
                    'Color',[0.90 0.05 0.05],'LineWidth',2.6, ...
                    'HitTest','off','PickableParts','none');
            end
        end

        if nDisplay>0
            ylim(axRaster,[0.5 nDisplay+0.5]);
            ticks = unique(round(linspace(1,nDisplay,min(8,nDisplay))));
            set(axRaster,'YTick',ticks, ...
                'YTickLabel',cellstr(num2str(ticks(:))), ...
                'YDir','reverse', ...
                'TickLabelInterpreter','tex');
        else
            ylim(axRaster,[0.5 1.5]);
            set(axRaster,'YTick',[],'YDir','reverse');
        end
        t_end = plane_offset + max(0,nFramesDisplay-1)/fs_display;
        if nFramesDisplay>1
            xlim(axRaster,[0 t_end]);
        else
            xlim(axRaster,[0 max(1/fs_display,t_end+1/fs_display)]);
        end
        set(axRaster,'XTickLabelMode','auto','XTickMode','auto');
        xlabel(axRaster,'Time (s)');
        ylabel(axRaster,'Rang cellule');
        box(axRaster,'on');

        % Reprendre aussi les bandes temporelles du raster principal.
        if nargin >= 6 && ~isempty(tuner_fig) && ishghandle(tuner_fig)
            if isappdata(tuner_fig,'bad_segs_time')
                bad_time = getappdata(tuner_fig,'bad_segs_time');
                if ~isempty(bad_time)
                    hBadSCE = create_badframe_patch(axRaster,bad_time);
                    if ~isempty(hBadSCE) && isgraphics(hBadSCE)
                        set(hBadSCE,'Tag','sce_raster_badframe_patch', ...
                            'HitTest','off','PickableParts','none');
                        uistack(hBadSCE,'bottom');
                    end
                end
            end
            if isappdata(tuner_fig,'stim_segs_time')
                stim_time = getappdata(tuner_fig,'stim_segs_time');
                if ~isempty(stim_time)
                    hStimSCE = create_stim_patch(axRaster,stim_time);
                    if ~isempty(hStimSCE) && isgraphics(hStimSCE)
                        set(hStimSCE,'Tag','sce_raster_stim_patch', ...
                            'HitTest','off','PickableParts','none');
                        uistack(hStimSCE,'bottom');
                        bad_obj = findobj(axRaster,'Tag','sce_raster_badframe_patch');
                        if ~isempty(bad_obj)
                            uistack(bad_obj,'bottom');
                        end
                    end
                end
            end
        end
        hold(axRaster,'off');

        if isempty(main_title)
            title(axRaster,'Raster trie des pics | SCEs en rouge', ...
                'Interpreter','none');
        else
            if iscell(main_title)
                main_title = strjoin(string(main_title),' ');
            end
            title(axRaster,sprintf('%s | SCEs en rouge', ...
                char(string(main_title))),'Interpreter','none');
        end

        % Si le raster principal est zoome, reprendre sa fenetre mais
        % TOUJOURS la limiter a la portion effectivement analysee. C'est
        % essentiel lorsque include_stims == false : le tuner principal peut
        % encore afficher l'acquisition complete alors que le calcul SCE est
        % volontairement croppe avant la premiere stimulation.
        analysis_xlim = [plane_offset, ...
            plane_offset + max(0,nFramesDisplay-1)/fs_display];
        if numel(main_xlim)==2 && all(isfinite(main_xlim)) && ...
                diff(main_xlim)>0
            clipped_xlim = [max(main_xlim(1),analysis_xlim(1)), ...
                min(main_xlim(2),analysis_xlim(2))];
            if diff(clipped_xlim)>0
                xlim(axRaster,clipped_xlim);
            else
                xlim(axRaster,analysis_xlim);
            end
        else
            xlim(axRaster,analysis_xlim);
        end
        if numel(main_ylim)==2 && all(isfinite(main_ylim)) && diff(main_ylim)>0
            ylim(axRaster,main_ylim);
        end
    end

    active_count = double(view.active_count(:).');
    null_median = double(view.null_median_n_cells(:).');
    null_q = double(view.null_percentile_n_cells(:).');
    final_threshold = double(view.threshold_n_cells(:).');
    time_s = plane_offset + double(view.window_time_s(:).');

    n = min([numel(active_count),numel(null_median),numel(null_q), ...
        numel(final_threshold),numel(time_s)]);
    if n == 0
        text(axActive,0.5,0.5,'Analyse SCE indisponible', ...
            'Units','normalized','HorizontalAlignment','center', ...
            'VerticalAlignment','middle');
        text(axNull,0.5,0.5,'Modele nul indisponible', ...
            'Units','normalized','HorizontalAlignment','center', ...
            'VerticalAlignment','middle');
        axis(axActive,'off');
        axis(axNull,'off');
        return;
    end

    active_count = active_count(1:n);
    null_median = null_median(1:n);
    null_q = null_q(1:n);
    final_threshold = final_threshold(1:n);
    time_s = time_s(1:n);

    nCells = size(Raster,1);
    if isfield(view,'n_cells') && isscalar(view.n_cells) && ...
            isfinite(double(view.n_cells)) && double(view.n_cells) > 0
        nCells = double(view.n_cells);
    end
    if nCells <= 0
        text(axActive,0.5,0.5,'Population vide', ...
            'Units','normalized','HorizontalAlignment','center', ...
            'VerticalAlignment','middle');
        text(axNull,0.5,0.5,'Population vide', ...
            'Units','normalized','HorizontalAlignment','center', ...
            'VerticalAlignment','middle');
        axis(axActive,'off');
        axis(axNull,'off');
        return;
    end

    null_pct = 99;
    if isfield(view,'null_percentile') && ...
            isscalar(view.null_percentile) && ...
            isfinite(double(view.null_percentile))
        null_pct = double(view.null_percentile);
    end
    n_shuffles = 500;
    jitter_sec = 1.0;
    min_cells = 15;
    excess_fraction = 0.10;
    if isfield(view,'n_shuffles') && isscalar(view.n_shuffles) && ...
            isfinite(double(view.n_shuffles))
        n_shuffles = round(double(view.n_shuffles));
    end
    if isfield(view,'jitter_sec') && isscalar(view.jitter_sec) && ...
            isfinite(double(view.jitter_sec))
        jitter_sec = double(view.jitter_sec);
    end
    if isfield(view,'minimum_threshold_n_cells') && ...
            isscalar(view.minimum_threshold_n_cells) && ...
            isfinite(double(view.minimum_threshold_n_cells))
        min_cells = double(view.minimum_threshold_n_cells);
    end
    if isfield(view,'min_excess_population_fraction') && ...
            isscalar(view.min_excess_population_fraction) && ...
            isfinite(double(view.min_excess_population_fraction))
        excess_fraction = double(view.min_excess_population_fraction);
    end

    % Graphe principal : aucun seuil n'est dessine. A la place, MAct garde
    % une trace noire de fond et les portions qui franchissent chaque critere
    % sont retracees directement avec une couleur propre. Le seuil final est
    % superpose en dernier et apparait donc en rouge lorsqu'une vraie zone SCE
    % est atteinte.
    excess_threshold = null_median + excess_fraction*nCells;
    valid_signal = isfinite(time_s) & isfinite(active_count);
    above_null = valid_signal & isfinite(null_q) & ...
        active_count >= null_q;
    above_excess = valid_signal & isfinite(excess_threshold) & ...
        active_count >= excess_threshold;
    above_final = valid_signal & isfinite(final_threshold) & ...
        active_count >= final_threshold;

    hold(axActive,'on');
    hActive = plot(axActive,time_s,active_count,'k-', ...
        'LineWidth',1.15,'DisplayName','MAct observe');

    plot_masked_sce_signal(axActive,time_s,active_count,above_null, ...
        [0.93 0.55 0.10],2.0);
    plot_masked_sce_signal(axActive,time_s,active_count,above_excess, ...
        [0.15 0.45 0.85],2.2);
    plot_masked_sce_signal(axActive,time_s,active_count,above_final, ...
        [0.90 0.05 0.05],3.0);

    % Handles uniquement pour la legende : les courbes colorees ci-dessus
    % sont segmentees par des NaN afin de ne colorer que les franchissements.
    hNull = plot(axActive,nan,nan,'-', ...
        'Color',[0.93 0.55 0.10],'LineWidth',2.0, ...
        'DisplayName',sprintf('MAct > P%.0f nul',null_pct));
    hExcess = plot(axActive,nan,nan,'-', ...
        'Color',[0.15 0.45 0.85],'LineWidth',2.2, ...
        'DisplayName',sprintf('MAct > mediane nulle + %.0f%% N', ...
        100*excess_fraction));
    hFinal = plot(axActive,nan,nan,'-', ...
        'Color',[0.90 0.05 0.05],'LineWidth',3.0, ...
        'DisplayName','MAct > seuil SCE final');

    if isfield(view,'sce_frames') && ~isempty(view.sce_frames)
        sce_ids = round(double(view.sce_frames(:)));
        sce_ids = sce_ids(sce_ids>=1 & sce_ids<=n);
        sce_ids = unique(sce_ids,'stable');
        if ~isempty(sce_ids)
            plot(axActive,time_s(sce_ids),active_count(sce_ids),'ro', ...
                'MarkerFaceColor','r','MarkerSize',6.5, ...
                'LineWidth',1.2,'HandleVisibility','off');
        end
    end
    hold(axActive,'off');
    ylabel(axActive,'Neurones actifs');
    title(axActive, ...
        ['Detection SCE | le signal change de couleur lorsqu''il depasse ' ...
         'les criteres ; rouge = seuil final'], ...
        'Interpreter','none');
    legend(axActive,[hActive hNull hExcess hFinal], ...
        'Location','northeast','Interpreter','none');
    y_main = active_count(:);
    y_main = y_main(isfinite(y_main));
    if isempty(y_main)
        ymax_main = max(15,min(nCells,20));
    else
        ymax_main = max(15,1.08*max(y_main));
    end
    if ymax_main <= 0
        ymax_main = 1;
    end
    ylim(axActive,[0 ymax_main]);
    box(axActive,'off');

    % Le dernier panneau n'est plus une serie temporelle. Il explique la
    % decision exactement au niveau du curseur rouge : MAct observe puis les
    % trois contraintes dont le maximum constitue le seuil final.
    if nargin >= 6 && ~isempty(tuner_fig) && ishghandle(tuner_fig) && ...
            isappdata(tuner_fig,'shared_movie_time')
        cursor_time = double(getappdata(tuner_fig,'shared_movie_time'));
    elseif isfield(view,'sce_frames') && ~isempty(view.sce_frames)
        first_sce = round(double(view.sce_frames(1)));
        first_sce = max(1,min(n,first_sce));
        cursor_time = time_s(first_sce);
    else
        cursor_time = time_s(max(1,round(n/2)));
    end
    plot_sce_threshold_cursor_panel( ...
        axNull,view,time_s,cursor_time,nCells,null_pct,n_shuffles, ...
        jitter_sec,min_cells,excess_fraction);

    % Le raster et MAct partagent exactement la fenetre temporelle du
    % raster principal du tuner. Ne pas recalculer ici un XLim a partir du
    % Raster SCE, car cela ferait diverger visuellement les deux rasters.
    if isgraphics(axRaster,'axes')
        xr = xlim(axRaster);
        if numel(xr)==2 && all(isfinite(xr)) && diff(xr)>0
            xlim(axActive,xr);
        end
    end

    % Le curseur temporel rouge peut etre deplace directement depuis la
    % figure complementaire. Un clic-glisse dans le raster ou dans MAct
    % appelle le meme seek partage que le tuner et les films. Les objets
    % graphiques des deux axes ne doivent pas intercepter ces clics.
    if nargin >= 6 && ~isempty(tuner_fig) && ishghandle(tuner_fig)
        results_fig = ancestor(axRaster,'figure');
        if ~isempty(results_fig) && isgraphics(results_fig)
            set(axRaster,'HitTest','on', ...
                'ButtonDownFcn', ...
                @(~,~) start_metrics_cursor_drag( ...
                    tuner_fig,results_fig,axRaster));
            set(axActive,'HitTest','on', ...
                'ButtonDownFcn', ...
                @(~,~) start_metrics_cursor_drag( ...
                    tuner_fig,results_fig,axActive));

            raster_children = allchild(axRaster);
            raster_children = raster_children( ...
                ~strcmp(get(raster_children,'Tag'),'metrics_shared_time_cursor'));
            if ~isempty(raster_children)
                try
                    set(raster_children,'HitTest','off','PickableParts','none');
                catch
                end
            end
            active_children = allchild(axActive);
            if ~isempty(active_children)
                try
                    set(active_children,'HitTest','off','PickableParts','none');
                catch
                end
            end
        end
    end

end


function plot_masked_sce_signal(ax,x,y,mask,line_color,line_width)
    % Retrace uniquement les portions du signal pour lesquelles MASK est vrai.
    % Les echantillons voisins sont inclus a la frontiere afin que le changement
    % de couleur reste continu et lisible au niveau d'un franchissement.
    if isempty(ax) || ~isgraphics(ax,'axes') || isempty(x) || isempty(y) || ...
            isempty(mask)
        return;
    end

    x = double(x(:).');
    y = double(y(:).');
    mask = logical(mask(:).');
    n = min([numel(x),numel(y),numel(mask)]);
    if n < 1
        return;
    end
    x = x(1:n);
    y = y(1:n);
    mask = mask(1:n) & isfinite(x) & isfinite(y);
    if ~any(mask)
        return;
    end

    % Etendre d'un echantillon de chaque cote pour colorer le segment qui
    % traverse effectivement le seuil, sans dessiner la courbe du seuil.
    draw_mask = mask;
    if n > 1
        draw_mask(1:end-1) = draw_mask(1:end-1) | mask(2:end);
        draw_mask(2:end) = draw_mask(2:end) | mask(1:end-1);
    end

    yy = y;
    yy(~draw_mask) = NaN;
    plot(ax,x,yy,'-', ...
        'Color',line_color, ...
        'LineWidth',line_width, ...
        'HandleVisibility','off', ...
        'HitTest','off','PickableParts','none');
end


function plot_sce_threshold_cursor_panel( ...
        ax,view,time_s,cursor_time,nCells,null_pct,n_shuffles, ...
        jitter_sec,min_cells,excess_fraction)
    if isempty(ax) || ~isgraphics(ax,'axes') || ...
            ~isstruct(view) || isempty(time_s)
        return;
    end

    active_count = double(view.active_count(:).');
    null_median = double(view.null_median_n_cells(:).');
    null_q = double(view.null_percentile_n_cells(:).');
    final_threshold = double(view.threshold_n_cells(:).');
    n = min([numel(time_s),numel(active_count),numel(null_median), ...
        numel(null_q),numel(final_threshold)]);

    cla(ax);
    axis(ax,'off');

    if n < 1
        text(ax,0.5,0.5,'Resume du seuil indisponible', ...
            'Units','normalized','HorizontalAlignment','center', ...
            'VerticalAlignment','middle');
        return;
    end

    time_s = double(time_s(1:n));
    active_count = active_count(1:n);
    null_median = null_median(1:n);
    null_q = null_q(1:n);
    final_threshold = final_threshold(1:n);
    excess_threshold = null_median + excess_fraction*nCells;

    valid = isfinite(time_s) & isfinite(active_count) & ...
        isfinite(null_median) & isfinite(null_q) & ...
        isfinite(excess_threshold) & isfinite(final_threshold);
    valid_idx = find(valid);
    if isempty(valid_idx)
        text(ax,0.5,0.5,'Aucune fenetre SCE valide', ...
            'Units','normalized','HorizontalAlignment','center', ...
            'VerticalAlignment','middle');
        return;
    end

    if ~isscalar(cursor_time) || ~isfinite(cursor_time)
        cursor_time = time_s(valid_idx(round((numel(valid_idx)+1)/2)));
    end

    % Toujours afficher des valeurs interpretable : si le curseur tombe sur
    % une fenetre invalide, utiliser la fenetre valide la plus proche et le
    % signaler explicitement plutot que d'afficher des NaN.
    [~,near_pos] = min(abs(time_s(valid_idx)-cursor_time));
    idx = valid_idx(near_pos); %#ok<NASGU>

    sce_ids = zeros(0,1);
    if isfield(view,'sce_frames') && ~isempty(view.sce_frames)
        sce_ids = unique(round(double(view.sce_frames(:))),'stable');
        sce_ids = sce_ids(sce_ids>=1 & sce_ids<=n);
    end
    formula_text = sprintf( ...
        'Seuil SCE(t) = max(P%.0f nul, mediane nulle + %.0f%% de N, %.0f cellules)', ...
        null_pct,100*excess_fraction,min_cells);

    % Panneau volontairement minimal : supprimer tout le texte qui suivait
    % la ligne "Sur l'enregistrement" et ne conserver que la definition
    % du seuil et les parametres generaux du modele nul.
    text(ax,0.01,0.72,formula_text, ...
        'Units','normalized','HorizontalAlignment','left', ...
        'VerticalAlignment','middle','FontWeight','bold', ...
        'FontSize',10,'Interpreter','none');
    text(ax,0.99,0.28,sprintf('%d shuffles | jitter +/- %.1f s | %d SCEs', ...
        n_shuffles,jitter_sec,numel(sce_ids)), ...
        'Units','normalized','HorizontalAlignment','right', ...
        'VerticalAlignment','middle','FontSize',8, ...
        'Color',[0.35 0.35 0.35],'Interpreter','none');
end

function update_sce_cursor_threshold_panel(results_fig,t_global)
    if isempty(results_fig) || ~isgraphics(results_fig) || ...
            ~isscalar(t_global) || ~isfinite(t_global) || ...
            ~isappdata(results_fig,'metrics_ax_sce_null') || ...
            ~isappdata(results_fig,'activity')
        return;
    end
    ax = getappdata(results_fig,'metrics_ax_sce_null');
    activity = getappdata(results_fig,'activity');
    if isempty(ax) || ~isgraphics(ax,'axes') || ...
            ~isstruct(activity) || ~isfield(activity,'sce_view') || ...
            ~isstruct(activity.sce_view)
        return;
    end
    view = activity.sce_view;
    if ~isfield(view,'window_time_s') || isempty(view.window_time_s)
        return;
    end

    tuner_fig = [];
    if isappdata(results_fig,'tuner_figure')
        tuner_fig = getappdata(results_fig,'tuner_figure');
    end
    plane_offset = 0;
    if ~isempty(tuner_fig) && ishghandle(tuner_fig) && ...
            isappdata(tuner_fig,'plane') && isappdata(tuner_fig,'fs_motion')
        plane_value = double(getappdata(tuner_fig,'plane'));
        fs_motion_value = double(getappdata(tuner_fig,'fs_motion'));
        if isscalar(plane_value) && isfinite(plane_value) && ...
                isscalar(fs_motion_value) && isfinite(fs_motion_value) && ...
                fs_motion_value > 0
            plane_offset = (plane_value-1)/fs_motion_value;
        end
    end
    time_s = plane_offset + double(view.window_time_s(:).');

    nCells = 0;
    if isfield(view,'n_cells') && isscalar(view.n_cells) && ...
            isfinite(double(view.n_cells)) && double(view.n_cells) > 0
        nCells = double(view.n_cells);
    elseif isfield(view,'Raster') && ~isempty(view.Raster)
        nCells = size(view.Raster,1);
    end
    if nCells <= 0
        return;
    end

    null_pct = 99;
    if isfield(view,'null_percentile') && isscalar(view.null_percentile) && ...
            isfinite(double(view.null_percentile))
        null_pct = double(view.null_percentile);
    end
    n_shuffles = 500;
    if isfield(view,'n_shuffles') && isscalar(view.n_shuffles) && ...
            isfinite(double(view.n_shuffles))
        n_shuffles = round(double(view.n_shuffles));
    end
    jitter_sec = 1.0;
    if isfield(view,'jitter_sec') && isscalar(view.jitter_sec) && ...
            isfinite(double(view.jitter_sec))
        jitter_sec = double(view.jitter_sec);
    end
    min_cells = 15;
    if isfield(view,'minimum_threshold_n_cells') && ...
            isscalar(view.minimum_threshold_n_cells) && ...
            isfinite(double(view.minimum_threshold_n_cells))
        min_cells = double(view.minimum_threshold_n_cells);
    end
    excess_fraction = 0.10;
    if isfield(view,'min_excess_population_fraction') && ...
            isscalar(view.min_excess_population_fraction) && ...
            isfinite(double(view.min_excess_population_fraction))
        excess_fraction = double(view.min_excess_population_fraction);
    end

    plot_sce_threshold_cursor_panel( ...
        ax,view,time_s,t_global,nCells,null_pct,n_shuffles, ...
        jitter_sec,min_cells,excess_fraction);
end

function plot_current_tuner_burst_panels( ...
        axRaw,axSmooth,activity,data_metrics,selection_info,sampling_rate,p)
    cla(axRaw);
    cla(axSmooth);
    axis(axRaw,'on');
    axis(axSmooth,'on');

    if strcmp(selection_info.population,'electroporated')
        branch = 'electroporated_plane';
        df_field = 'DF_electroporated_by_plane';
        raster_field = 'Raster_electroporated_by_plane';
        threshold_field = 'thresholds_electroporated_by_plane';
        noise_field = 'noise_est_electroporated_by_plane';
        label = 'Électroporée';
    else
        branch = 'gcamp_plane';
        df_field = 'DF_gcamp_by_plane';
        raster_field = 'Raster_gcamp_by_plane';
        threshold_field = 'thresholds_gcamp_by_plane';
        noise_field = 'noise_est_gcamp_by_plane';
        label = 'GCaMP';
    end

    idx = selection_info.local_index;
    DF = get_metrics_plane_matrix(data_metrics,branch,df_field,p);
    Raster = get_metrics_plane_matrix(data_metrics,branch,raster_field,p);
    thresholds = get_metrics_plane_matrix(data_metrics,branch,threshold_field,p);
    noise_est = get_metrics_plane_matrix(data_metrics,branch,noise_field,p);
    if isempty(idx) || isempty(DF) || idx<1 || idx>size(DF,1)
        text(axRaw,0.5,0.5, ...
            'Cellule courante hors population calculée', ...
            'Units','normalized','HorizontalAlignment','center', ...
            'VerticalAlignment','middle');
        title(axRaw,'Bursts de la cellule courante','Interpreter','none');
        text(axSmooth,0.5,0.5,'Signal lissé indisponible', ...
            'Units','normalized','HorizontalAlignment','center', ...
            'VerticalAlignment','middle');
        title(axSmooth,'Signal lissé utilisé pour les bursts', ...
            'Interpreter','none');
        axis(axRaw,'off');
        axis(axSmooth,'off');
        return;
    end

    x_original = double(DF(idx,:));
    nFrames = numel(x_original);
    t = (0:nFrames-1)./sampling_rate;
    bad = get_metrics_bad_frame_mask(data_metrics,p,nFrames);
    [x_clean,interpolated,unfilled_bad] = ...
        metrics_interpolate_bad_frames(x_original,bad);
    visible_x = x_clean;
    visible_x(unfilled_bad | ~isfinite(visible_x)) = NaN;

    sigma = NaN;
    if ~isempty(noise_est) && idx<=numel(noise_est)
        sigma = double(noise_est(idx));
    end
    burst_options = struct();
    if isstruct(activity) && isfield(activity,'burst_options') && ...
            isstruct(activity.burst_options)
        burst_options = activity.burst_options;
    end
    smooth_window_s = metrics_burst_option(burst_options,'envelope_window_s',1);
    onset_snr = metrics_burst_option(burst_options,'onset_snr',3);
    offset_snr = metrics_burst_option(burst_options,'offset_snr',2);
    smooth_frames = max(1,round(smooth_window_s*sampling_rate));
    if mod(smooth_frames,2)==0
        smooth_frames = smooth_frames+1;
    end
    envelope = metrics_compute_burst_envelope( ...
        x_clean,sigma,smooth_frames);

    intervals = get_metrics_burst_intervals( ...
        activity,branch,p,idx);

    hold(axRaw,'on');
    plot(axRaw,t,visible_x,'k-','LineWidth',0.8);
    if any(interpolated)
        transitions = diff([false interpolated false]);
        starts = find(transitions==1);
        ends = find(transitions==-1)-1;
        for r = 1:numel(starts)
            ids = max(1,starts(r)-1):min(nFrames,ends(r)+1);
            plot(axRaw,t(ids),visible_x(ids),'--', ...
                'Color',[0.55 0.55 0.55],'LineWidth',1.2);
        end
    end
    if ~isempty(Raster) && idx<=size(Raster,1)
        peaks = find(Raster(idx,:)~=0 & ~bad & isfinite(x_original));
        if ~isempty(peaks)
            plot(axRaw,t(peaks),x_clean(peaks),'o','LineStyle','none', ...
                'MarkerSize',4,'Color',[0.2 0.45 0.8]);
        end
    end
    if ~isempty(thresholds) && idx<=numel(thresholds) && ...
            isfinite(thresholds(idx))
        yline(axRaw,double(thresholds(idx)),'--','LineWidth',1);
    end
    for k = 1:size(intervals,1)
        metrics_draw_red_interval( ...
            axRaw,x_clean,unfilled_bad,intervals(k,:),sampling_rate);
    end
    hold(axRaw,'off');
    ylabel(axRaw,'\DeltaF/F');
    title(axRaw,sprintf('Bursts | %s | Cellule %d', ...
        label,selection_info.cell_id),'Interpreter','none');
    box(axRaw,'off');

    hold(axSmooth,'on');
    plot(axSmooth,t,envelope,'LineWidth',1.0, ...
        'Color',[0.30 0.24 0.65]);
    for k = 1:size(intervals,1)
        metrics_draw_red_interval( ...
            axSmooth,envelope,~isfinite(envelope), ...
            intervals(k,:),sampling_rate);
    end
    yline(axSmooth,onset_snr,'--','LineWidth',1, ...
        'Color',[0.08 0.45 0.80],'Label','Entrée');
    yline(axSmooth,offset_snr,'--','LineWidth',1, ...
        'Color',[0.12 0.55 0.25],'Label','Sortie');
    hold(axSmooth,'off');
    xlabel(axSmooth,'Temps (s)');
    ylabel(axSmooth,'Signal lissé (\sigma)');
    title(axSmooth,sprintf('Enveloppe bursts | %.2f s',smooth_window_s), ...
        'Interpreter','none');
    box(axSmooth,'off');

    if ~isempty(t)
        xmax = max(1/sampling_rate,t(end));
        xlim(axRaw,[0 xmax]);
        xlim(axSmooth,[0 xmax]);
    end
end

function intervals = get_metrics_burst_intervals(activity,branch,p,idx)
    intervals = zeros(0,2);
    if ~isstruct(activity) || ~isfield(activity,branch) || ...
            ~isstruct(activity.(branch)) || ...
            ~isfield(activity.(branch),'activity')
        return;
    end
    A = activity.(branch).activity;
    if ~isfield(A,'burst_intervals_by_plane') || ...
            ~iscell(A.burst_intervals_by_plane) || ...
            numel(A.burst_intervals_by_plane)<p || ...
            ~iscell(A.burst_intervals_by_plane{p}) || ...
            numel(A.burst_intervals_by_plane{p})<idx || ...
            isempty(A.burst_intervals_by_plane{p}{idx})
        return;
    end
    intervals = double(A.burst_intervals_by_plane{p}{idx});
end

function value = metrics_burst_option(options,name,default_value)
    value = default_value;
    if isstruct(options) && isfield(options,name) && ...
            isnumeric(options.(name)) && isscalar(options.(name)) && ...
            isfinite(options.(name))
        value = double(options.(name));
    end
end

function bad = get_metrics_bad_frame_mask(data_metrics,p,nFrames)
    bad = false(1,nFrames);
    if ~isstruct(data_metrics) || ~isfield(data_metrics,'motion') || ...
            ~isstruct(data_metrics.motion) || ...
            ~isfield(data_metrics.motion,'bad_segs_group') || ...
            ~iscell(data_metrics.motion.bad_segs_group) || ...
            isempty(data_metrics.motion.bad_segs_group)
        return;
    end
    by_plane = data_metrics.motion.bad_segs_group{1};
    if iscell(by_plane)
        if numel(by_plane)<p
            return;
        end
        bad_segs = by_plane{p};
    else
        if p~=1
            return;
        end
        bad_segs = by_plane;
    end
    bad = metrics_bad_segs_to_mask(bad_segs,nFrames);
end

function [x_clean,interpolated,unfilled_bad] = ...
    metrics_interpolate_bad_frames(x,bad_frame_mask)
    x_clean = double(x(:).');
    nFrames = numel(x_clean);
    bad_frame_mask = logical(bad_frame_mask(:).');
    if numel(bad_frame_mask)<nFrames
        bad_frame_mask(end+1:nFrames) = false;
    elseif numel(bad_frame_mask)>nFrames
        bad_frame_mask = bad_frame_mask(1:nFrames);
    end
    interpolated = false(1,nFrames);
    transitions = diff([false bad_frame_mask false]);
    starts = find(transitions==1);
    ends = find(transitions==-1)-1;
    for r = 1:numel(starts)
        first = starts(r);
        last = ends(r);
        before = first-1;
        after = last+1;
        if before<1 || after>nFrames || ...
                ~isfinite(x_clean(before)) || ~isfinite(x_clean(after))
            continue;
        end
        missing = first:last;
        x_clean(missing) = x_clean(before) + ...
            (x_clean(after)-x_clean(before)).* ...
            ((missing-before)./(after-before));
        interpolated(missing) = true;
    end
    unfilled_bad = bad_frame_mask & ~interpolated;
    x_clean(unfilled_bad) = NaN;
end

function envelope = metrics_compute_burst_envelope(x,sigma,smooth_frames)
    envelope = nan(size(x));
    if ~isfinite(sigma) || sigma<=0
        return;
    end
    valid = isfinite(x);
    transitions = diff([false valid false]);
    starts = find(transitions==1);
    ends = find(transitions==-1)-1;
    for s = 1:numel(starts)
        ids = starts(s):ends(s);
        envelope(ids) = movmean(max(x(ids),0)./sigma,smooth_frames);
    end
end

function metrics_draw_red_interval(ax,x,bad,interval,sampling_rate)
    n = numel(x);
    left = max(1,double(interval(1)));
    right = min(n,double(interval(2)));
    if ~all(isfinite([left right])) || right<left
        return;
    end
    ids = ceil(left):floor(right);
    xx = [left double(ids) right];
    yy = nan(size(xx));
    if ~isempty(ids)
        yy(2:end-1) = x(ids);
        yy([false bad(ids) false]) = NaN;
    end
    yy(1) = metrics_trace_at_frame(x,bad,left);
    yy(end) = metrics_trace_at_frame(x,bad,right);
    plot(ax,(xx-1)./sampling_rate,yy,'r-','LineWidth',2.2);
end

function y = metrics_trace_at_frame(x,bad,frame)
    a = floor(frame);
    b = ceil(frame);
    a = max(1,min(numel(x),a));
    b = max(1,min(numel(x),b));
    goodA = ~bad(a) && isfinite(x(a));
    goodB = ~bad(b) && isfinite(x(b));
    if goodA && goodB
        y = x(a) + (frame-a).*(x(b)-x(a));
    elseif goodA
        y = x(a);
    elseif goodB
        y = x(b);
    else
        y = NaN;
    end
end

function initialize_metrics_raster_navigation(tuner_fig,results_fig)
    % Curseur de navigation cellulaire des figures complementaires contenant
    % un raster (States / SCEs / Clusters). Meme logique que dans le tuner :
    % slider vertical a droite + fleche noire sur la cellule courante.
    if isempty(tuner_fig) || ~ishghandle(tuner_fig) || ...
            isempty(results_fig) || ~isgraphics(results_fig,'figure') || ...
            ~isappdata(results_fig,'metrics_measure')
        return;
    end
    measure_name = lower(strtrim(char(string( ...
        getappdata(results_fig,'metrics_measure')))));
    [ax,~] = get_metrics_raster_axis(results_fig,measure_name);
    if isempty(ax) || ~isgraphics(ax,'axes')
        return;
    end

    setappdata(results_fig,'metrics_raster_display_ids',zeros(0,1));
    setappdata(results_fig,'metrics_raster_slider_syncing',false);
    setappdata(results_fig,'metrics_raster_resize_sync_busy',false);

    hSlider = uicontrol( ...
        'Parent',results_fig, ...
        'Style','slider', ...
        'Units','pixels', ...
        'Position',[1 1 12 40], ...
        'Min',0, ...
        'Max',1, ...
        'Value',1, ...
        'SliderStep',[1 1], ...
        'Enable','off', ...
        'Visible','off', ...
        'Tag','metrics_raster_cell_slider', ...
        'TooltipString','Navigation dans les cellules du raster complementaire', ...
        'Callback',@(src,~) metrics_raster_slider_callback( ...
            tuner_fig,results_fig,src));
    setappdata(results_fig,'metrics_raster_cell_slider',hSlider);
    setappdata(results_fig,'metrics_raster_cell_arrow',[]);

    % Mettre a jour l'alignement lors d'un zoom Y ou d'une modification de
    % geometrie du tiledlayout. Ces listeners ne changent jamais la cellule.
    listeners = [ ...
        addlistener(ax,'YLim','PostSet', ...
            @(~,~) update_metrics_raster_navigation(tuner_fig,results_fig)), ...
        addlistener(ax,'Position','PostSet', ...
            @(~,~) update_metrics_raster_navigation(tuner_fig,results_fig)), ...
        addlistener(ax,'YDir','PostSet', ...
            @(~,~) update_metrics_raster_navigation(tuner_fig,results_fig))];
    setappdata(results_fig,'metrics_raster_navigation_listeners',listeners);
    set(results_fig,'SizeChangedFcn', ...
        @(~,~) sync_metrics_raster_navigation_after_resize( ...
            tuner_fig,results_fig));
end

function [ax,axis_field] = get_metrics_raster_axis(results_fig,measure_name)
    ax = [];
    axis_field = '';
    if isempty(results_fig) || ~isgraphics(results_fig,'figure')
        return;
    end
    if nargin < 2 || isempty(measure_name)
        if ~isappdata(results_fig,'metrics_measure')
            return;
        end
        measure_name = lower(strtrim(char(string( ...
            getappdata(results_fig,'metrics_measure')))));
    end
    switch lower(strtrim(char(string(measure_name))))
        case 'states'
            axis_field = 'metrics_ax_state_raster';
        case 'sce'
            axis_field = 'metrics_ax_sce_raster';
        case 'clusters'
            axis_field = 'metrics_ax_clusters_raster';
        otherwise
            return;
    end
    if isappdata(results_fig,axis_field)
        candidate = getappdata(results_fig,axis_field);
        if ~isempty(candidate) && isgraphics(candidate,'axes')
            ax = candidate;
        end
    end
end

function sync_metrics_raster_navigation_after_resize(tuner_fig,results_fig)
    if isempty(results_fig) || ~isgraphics(results_fig,'figure')
        return;
    end
    if isappdata(results_fig,'metrics_raster_resize_sync_busy') && ...
            getappdata(results_fig,'metrics_raster_resize_sync_busy')
        return;
    end
    setappdata(results_fig,'metrics_raster_resize_sync_busy',true);
    cleanup = onCleanup(@() setappdata_if_valid( ...
        results_fig,'metrics_raster_resize_sync_busy',false)); %#ok<NASGU>
    try
        drawnow limitrate nocallbacks;
    catch
        drawnow;
    end
    update_metrics_raster_navigation(tuner_fig,results_fig);
end

function figPix = get_figure_pixel_position_metrics(fig)
    figPix = [];
    if isempty(fig) || ~isgraphics(fig,'figure')
        return;
    end
    old_units = get(fig,'Units');
    cleanup = onCleanup(@() set(fig,'Units',old_units)); %#ok<NASGU>
    try
        set(fig,'Units','pixels');
        figPix = double(get(fig,'Position'));
    catch
        figPix = [];
    end
end

function update_metrics_raster_navigation(tuner_fig,results_fig)
    % Synchronise le slider vertical et la fleche noire avec la cellule
    % courante du tuner et avec la fenetre Y actuellement visible.
    if isempty(tuner_fig) || ~ishghandle(tuner_fig) || ...
            isempty(results_fig) || ~isgraphics(results_fig,'figure') || ...
            ~isappdata(results_fig,'metrics_raster_cell_slider')
        return;
    end
    [ax,~] = get_metrics_raster_axis(results_fig,[]);
    if isempty(ax) || ~isgraphics(ax,'axes')
        return;
    end
    hSlider = getappdata(results_fig,'metrics_raster_cell_slider');
    if isempty(hSlider) || ~isgraphics(hSlider)
        return;
    end

    ids = zeros(0,1);
    if isappdata(results_fig,'metrics_raster_display_ids')
        ids = getappdata(results_fig,'metrics_raster_display_ids');
    end
    ids = round(double(ids(:)));
    ids = ids(isfinite(ids) & ids>=1);
    n = numel(ids);

    % Geometrie en pixels dans le referentiel de la figure. Une marge a
    % droite du plot_panel a ete reservee pour ne jamais recouvrir le raster.
    try
        axPix = getpixelposition(ax,true);
        figPix = get_figure_pixel_position_metrics(results_fig);
    catch
        axPix = [];
        figPix = [];
    end
    if numel(axPix)==4 && numel(figPix)==4 && ...
            all(isfinite([axPix figPix])) && ...
            axPix(3)>0 && axPix(4)>0 && figPix(3)>0 && figPix(4)>0
        sliderW = max(9,round(0.008*figPix(3)));
        arrowGap = max(26,round(0.022*figPix(3)));
        sliderX = axPix(1) + axPix(3) + arrowGap;
        % Empêcher un debordement hors de la figure sur de petits ecrans.
        sliderX = min(sliderX,figPix(3)-sliderW-3);
        vertical_margin = min(axPix(2), ...
            figPix(4)-axPix(2)-axPix(4));
        endcap = max(0,min(round(0.010*figPix(4)), ...
            floor(vertical_margin-2)));
        set(hSlider,'Units','pixels','Position',[ ...
            sliderX,axPix(2)-endcap,sliderW,axPix(4)+2*endcap]);
    end

    yl = ylim(ax);
    first_visible = max(1,ceil(yl(1)));
    last_visible = min(n,floor(yl(2)));
    if n==0 || any(~isfinite(yl)) || diff(yl)<=0 || ...
            first_visible>last_visible
        set(hSlider,'Visible','off','Enable','off');
        update_metrics_raster_arrow(tuner_fig,results_fig,ax,ids,[]);
        return;
    end

    cid = [];
    if isappdata(tuner_fig,'cell_id')
        cid = getappdata(tuner_fig,'cell_id');
    end
    row = [];
    if ~isempty(cid) && isscalar(cid) && isfinite(double(cid))
        row = find(ids==round(double(cid)),1);
    end

    % Le slider reste utilisable meme si la cellule courante n'appartient
    % pas a cette metrique ; dans ce cas le thumb se place sur la premiere
    % ligne visible et seule la fleche est masquee.
    slider_row = row;
    if isempty(slider_row) || slider_row<first_visible || slider_row>last_visible
        slider_row = first_visible;
    end

    setappdata(results_fig,'metrics_raster_slider_syncing',true);
    cleanup = onCleanup(@() setappdata_if_valid( ...
        results_fig,'metrics_raster_slider_syncing',false)); %#ok<NASGU>
    set(hSlider,'Visible','on');

    full_view = n>1 && ...
        all(abs(yl-[0.5 n+0.5]) < 1e-6*max(1,n));
    if n==1
        set(hSlider,'Enable','off','Min',0,'Max',1,'Value',1, ...
            'SliderStep',[1 1]);
    elseif full_view
        if strcmp(get(ax,'YDir'),'reverse')
            value = n-slider_row+1;
        else
            value = slider_row;
        end
        small_step = 1/(n-1);
        large_step = min(1,max(small_step,5/(n-1)));
        set(hSlider,'Enable','on','Min',1,'Max',n,'Value',value, ...
            'SliderStep',[small_step large_step]);
    else
        span = diff(yl);
        if strcmp(get(ax,'YDir'),'reverse')
            value = yl(2)-slider_row;
        else
            value = slider_row-yl(1);
        end
        value = max(0,min(span,value));
        small_step = min(1,1/max(span,eps));
        large_step = min(1,5/max(span,eps));
        set(hSlider,'Enable','on','Min',0,'Max',span,'Value',value, ...
            'SliderStep',[small_step large_step]);
    end

    update_metrics_raster_arrow(tuner_fig,results_fig,ax,ids,row);
    try
        drawnow limitrate nocallbacks;
    catch
        drawnow;
    end
end

function update_metrics_raster_arrow(tuner_fig,results_fig,ax,ids,row)
    if isempty(results_fig) || ~isgraphics(results_fig,'figure')
        return;
    end
    hArrow = [];
    if isappdata(results_fig,'metrics_raster_cell_arrow')
        hArrow = getappdata(results_fig,'metrics_raster_cell_arrow');
    end
    if isempty(row) || isempty(ids) || isempty(ax) || ...
            ~isgraphics(ax,'axes')
        if ~isempty(hArrow) && isgraphics(hArrow)
            set(hArrow,'Visible','off');
        end
        return;
    end
    yl = ylim(ax);
    if numel(yl)~=2 || any(~isfinite(yl)) || yl(2)<=yl(1) || ...
            row<yl(1) || row>yl(2)
        if ~isempty(hArrow) && isgraphics(hArrow)
            set(hArrow,'Visible','off');
        end
        return;
    end
    if ~isappdata(results_fig,'metrics_raster_cell_slider')
        return;
    end
    hSlider = getappdata(results_fig,'metrics_raster_cell_slider');
    if isempty(hSlider) || ~isgraphics(hSlider)
        return;
    end
    try
        axPix = getpixelposition(ax,true);
        sliderPix = getpixelposition(hSlider,false);
        figPix = get_figure_pixel_position_metrics(results_fig);
    catch
        return;
    end
    if numel(axPix)~=4 || numel(sliderPix)~=4 || numel(figPix)~=4
        return;
    end
    % Convertir le rang de cellule en coordonnee pixel du CENTRE de la
    % ligne correspondante. La figure complementaire utilise un uicontrol
    % de texte pour la fleche ; son rendu peut legerement decaler la pointe
    % vers le haut selon la police/plateforme. On compense donc tres peu,
    % puis on borne strictement la fleche a la hauteur utile du raster pour
    % eviter toute impression de mauvais alignement sur la premiere/derniere
    % ligne visible.
    fraction = (row-yl(1))/(yl(2)-yl(1));
    if strcmp(get(ax,'YDir'),'reverse')
        fraction = 1-fraction;
    end
    fraction = max(0,min(1,fraction));
    yRowPix = axPix(2) + axPix(4)*fraction;
    arrowH = max(18,round(0.028*figPix(4)));
    xArrowPix = axPix(1) + axPix(3) + 1;
    arrowW = max(14,min(max(22,round(0.020*figPix(3))), ...
        sliderPix(1)-xArrowPix-1));
    arrow_visual_y_offset_px = -3;
    yArrowPix = round(yRowPix - arrowH/2 + arrow_visual_y_offset_px);
    minY = round(axPix(2));
    maxY = round(axPix(2) + axPix(4) - arrowH);
    if maxY < minY
        maxY = minY;
    end
    yArrowPix = max(minY,min(maxY,yArrowPix));

    if isempty(hArrow) || ~isgraphics(hArrow,'uicontrol')
        if ~isempty(hArrow) && isgraphics(hArrow)
            delete(hArrow);
        end
        hArrow = uicontrol( ...
            'Parent',results_fig, ...
            'Style','text', ...
            'Units','pixels', ...
            'String',char(8592), ...
            'FontSize',16, ...
            'FontWeight','bold', ...
            'ForegroundColor',[0 0 0], ...
            'BackgroundColor','w', ...
            'HorizontalAlignment','center', ...
            'Enable','inactive', ...
            'HitTest','off', ...
            'Tag','metrics_current_cell_raster_arrow');
        setappdata(results_fig,'metrics_raster_cell_arrow',hArrow);
    end
    set(hArrow, ...
        'Units','pixels', ...
        'Position',[xArrowPix yArrowPix arrowW arrowH], ...
        'String',char(8592), ...
        'Visible','on');
    try
        uistack(hArrow,'top');
    catch
    end
end

function metrics_raster_slider_callback(tuner_fig,results_fig,hSlider)
    if isempty(tuner_fig) || ~ishghandle(tuner_fig) || ...
            isempty(results_fig) || ~isgraphics(results_fig,'figure') || ...
            isempty(hSlider) || ~isgraphics(hSlider) || ...
            (isappdata(results_fig,'metrics_raster_slider_syncing') && ...
             getappdata(results_fig,'metrics_raster_slider_syncing'))
        return;
    end
    [ax,~] = get_metrics_raster_axis(results_fig,[]);
    if isempty(ax) || ~isgraphics(ax,'axes') || ...
            ~isappdata(results_fig,'metrics_raster_display_ids')
        return;
    end
    ids = round(double(getappdata( ...
        results_fig,'metrics_raster_display_ids')));
    ids = ids(:);
    ids = ids(isfinite(ids) & ids>=1);
    n = numel(ids);
    if n==0
        return;
    end
    yl = ylim(ax);
    first_visible = max(1,ceil(yl(1)));
    last_visible = min(n,floor(yl(2)));
    if first_visible>last_visible
        return;
    end
    requested_value = double(get(hSlider,'Value'));
    full_view = n>1 && ...
        all(abs(yl-[0.5 n+0.5]) < 1e-6*max(1,n));
    if n==1
        row = 1;
    elseif full_view
        if strcmp(get(ax,'YDir'),'reverse')
            row = n-round(requested_value)+1;
        else
            row = round(requested_value);
        end
    elseif strcmp(get(ax,'YDir'),'reverse')
        row = round(yl(2)-requested_value);
    else
        row = round(yl(1)+requested_value);
    end
    row = max(first_visible,min(last_visible,row));
    cid = ids(row);

    if ~isappdata(tuner_fig,'order_cells')
        return;
    end
    order_cells = round(double(getappdata(tuner_fig,'order_cells')));
    order_cells = order_cells(:);
    idx = find(order_cells==cid,1);
    if isempty(idx)
        [found,ranks] = ismember(order_cells,ids);
        visible_eligible = found & ranks>=first_visible & ranks<=last_visible;
        eligible = find(visible_eligible);
        if isempty(eligible)
            update_metrics_raster_navigation(tuner_fig,results_fig);
            return;
        end
        [~,nearest] = min(abs(ranks(eligible)-row));
        idx = eligible(nearest);
    end

    update_current_cell(tuner_fig,idx);
    update_metrics_raster_navigation(tuner_fig,results_fig);
end

function sync_metrics_raster_view(tuner_fig)
    if isempty(tuner_fig) || ~ishghandle(tuner_fig) || ...
            ~isappdata(tuner_fig,'metrics_results_figure') || ...
            ~isappdata(tuner_fig,'axRaster')
        return;
    end

    % Un changement de cellule peut remettre TEMPORAIREMENT le raster
    % principal sur toute l'acquisition pendant son redraw. Ne jamais
    % transmettre cette vue transitoire aux rasters complementaires.
    if isappdata(tuner_fig,'suspend_metrics_raster_view_sync')
        value = getappdata(tuner_fig,'suspend_metrics_raster_view_sync');
        if isscalar(value) && logical(value)
            return;
        end
    end
    results_fig = getappdata(tuner_fig,'metrics_results_figure');
    axMain = getappdata(tuner_fig,'axRaster');
    if isempty(results_fig) || ~isgraphics(results_fig) || ...
            isempty(axMain) || ~isgraphics(axMain,'axes')
        return;
    end
    if isappdata(results_fig,'metrics_raster_view_sync_busy') && ...
            getappdata(results_fig,'metrics_raster_view_sync_busy')
        return;
    end
    measure_name = '';
    if isappdata(results_fig,'metrics_measure')
        measure_name = lower(char(string( ...
            getappdata(results_fig,'metrics_measure'))));
    end
    target_field = '';
    if strcmp(measure_name,'states')
        target_field = 'metrics_ax_state_raster';
    elseif strcmp(measure_name,'sce')
        target_field = 'metrics_ax_sce_raster';
    elseif strcmp(measure_name,'clusters')
        target_field = 'metrics_ax_clusters_raster';
    end
    if isempty(target_field) || ~isappdata(results_fig,target_field)
        return;
    end
    axTarget = getappdata(results_fig,target_field);
    if isempty(axTarget) || ~isgraphics(axTarget,'axes')
        return;
    end
    xl = xlim(axMain);
    yl = ylim(axMain);
    if numel(xl)~=2 || numel(yl)~=2 || ...
            ~all(isfinite([xl yl])) || diff(xl)<=0 || diff(yl)<=0
        return;
    end

    % Ne jamais autoriser la synchronisation du raster principal a etendre
    % une figure complementaire au-dela de la partie analysee/croppee.
    analysis_xlim = [];
    if strcmp(measure_name,'states') && ...
            isappdata(results_fig,'metrics_states_analysis_xlim')
        analysis_xlim = getappdata(results_fig,'metrics_states_analysis_xlim');
    elseif strcmp(measure_name,'sce') && ...
            isappdata(results_fig,'metrics_sce_analysis_xlim')
        analysis_xlim = getappdata(results_fig,'metrics_sce_analysis_xlim');
    elseif strcmp(measure_name,'clusters') && ...
            isappdata(results_fig,'metrics_clusters_analysis_xlim')
        analysis_xlim = getappdata( ...
            results_fig,'metrics_clusters_analysis_xlim');
    end
    if numel(analysis_xlim)==2 && all(isfinite(analysis_xlim)) && ...
            diff(analysis_xlim)>0
        xl = [max(xl(1),analysis_xlim(1)), ...
              min(xl(2),analysis_xlim(2))];
        if diff(xl)<=0
            xl = analysis_xlim;
        end
    end

    setappdata(results_fig,'metrics_raster_view_sync_busy',true);
    cleanup = onCleanup(@() setappdata_if_valid( ...
        results_fig,'metrics_raster_view_sync_busy',false)); %#ok<NASGU>
    set(axTarget,'XLim',xl,'YLim',yl);
    update_metrics_raster_navigation(tuner_fig,results_fig);
end

function sync_metrics_time_cursor_on_axis( ...
        tuner_fig,results_fig,axis_field,cursor_field,t_global)
    % Met a jour/recree le curseur temporel sur UN SEUL axe. Utilise lors
    % du changement de cellule dans la figure States afin de ne jamais
    % toucher au raster ou aux autres panneaux statiques.
    if isempty(tuner_fig) || ~ishghandle(tuner_fig) || ...
            isempty(results_fig) || ~isgraphics(results_fig) || ...
            ~isscalar(t_global) || ~isfinite(t_global) || ...
            ~isappdata(results_fig,axis_field)
        return;
    end
    ax = getappdata(results_fig,axis_field);
    if isempty(ax) || ~isgraphics(ax,'axes')
        return;
    end
    h = [];
    if isappdata(results_fig,cursor_field)
        h = getappdata(results_fig,cursor_field);
    end
    if isempty(h) || ~isgraphics(h)
        h = xline(ax,t_global,'r-','LineWidth',1.6, ...
            'Tag','metrics_shared_time_cursor', ...
            'HandleVisibility','off');
        setappdata(results_fig,cursor_field,h);
    else
        h.Value = t_global;
    end
    set(h,'HitTest','on','PickableParts','visible', ...
        'ButtonDownFcn', ...
        @(~,~) start_metrics_cursor_drag(tuner_fig,results_fig,ax));
end

function sync_metrics_time_cursor(tuner_fig,t_global)
    if isempty(tuner_fig) || ~ishghandle(tuner_fig) || ...
            ~isscalar(t_global) || ~isfinite(t_global) || ...
            ~isappdata(tuner_fig,'metrics_results_figure')
        return;
    end
    results_fig = getappdata(tuner_fig,'metrics_results_figure');
    if isempty(results_fig) || ~isgraphics(results_fig)
        return;
    end
    axis_fields = { ...
        'metrics_ax_raw', ...
        'metrics_ax_smooth', ...
        'metrics_ax_motion_energy', ...
        'metrics_ax_sce_raster', ...
        'metrics_ax_clusters_raster', ...
        'metrics_ax_clusters_active', ...
        'metrics_ax_state_mean', ...
        'metrics_ax_state_raster', ...
        'metrics_ax_state_trace'};
    cursor_fields = { ...
        'metrics_time_cursor_raw', ...
        'metrics_time_cursor_smooth', ...
        'metrics_time_cursor_motion_energy', ...
        'metrics_time_cursor_sce_raster', ...
        'metrics_time_cursor_clusters_raster', ...
        'metrics_time_cursor_clusters_active', ...
        'metrics_time_cursor_state_mean', ...
        'metrics_time_cursor_state_raster', ...
        'metrics_time_cursor_state_trace'};
    for k = 1:numel(axis_fields)
        if ~isappdata(results_fig,axis_fields{k})
            continue;
        end
        ax = getappdata(results_fig,axis_fields{k});
        if isempty(ax) || ~isgraphics(ax,'axes')
            continue;
        end
        h = [];
        if isappdata(results_fig,cursor_fields{k})
            h = getappdata(results_fig,cursor_fields{k});
        end
        if isempty(h) || ~isgraphics(h)
            h = xline(ax,t_global,'r-','LineWidth',1.6, ...
                'Tag','metrics_shared_time_cursor', ...
                'HandleVisibility','off');
            setappdata(results_fig,cursor_fields{k},h);
        else
            h.Value = t_global;
        end
        set(h,'HitTest','on','PickableParts','visible', ...
            'ButtonDownFcn', ...
            @(~,~) start_metrics_cursor_drag(tuner_fig,results_fig,ax));
    end

    % Pour les SCEs, le panneau inferieur explique dynamiquement la
    % decomposition du seuil exactement au temps indique par le curseur.
    update_sce_cursor_threshold_panel(results_fig,t_global);
end

function start_metrics_cursor_drag(tuner_fig,results_fig,source_ax)
    if isempty(tuner_fig) || ~ishghandle(tuner_fig) || ...
            isempty(results_fig) || ~isgraphics(results_fig) || ...
            isempty(source_ax) || ~isgraphics(source_ax,'axes')
        return;
    end
    prepare_manual_movie_seek(tuner_fig);
    setappdata(results_fig,'metrics_cursor_drag_axis',source_ax);
    setappdata(results_fig,'metrics_cursor_old_motion', ...
        get(results_fig,'WindowButtonMotionFcn'));
    setappdata(results_fig,'metrics_cursor_old_up', ...
        get(results_fig,'WindowButtonUpFcn'));
    set(results_fig,'WindowButtonMotionFcn', ...
        @(~,~) drag_metrics_cursor(tuner_fig,results_fig));
    set(results_fig,'WindowButtonUpFcn', ...
        @(~,~) stop_metrics_cursor_drag(tuner_fig,results_fig));
    drag_metrics_cursor(tuner_fig,results_fig);
end

function drag_metrics_cursor(tuner_fig,results_fig)
    if isempty(tuner_fig) || ~ishghandle(tuner_fig) || ...
            isempty(results_fig) || ~isgraphics(results_fig) || ...
            ~isappdata(results_fig,'metrics_cursor_drag_axis')
        return;
    end
    ax = getappdata(results_fig,'metrics_cursor_drag_axis');
    if isempty(ax) || ~isgraphics(ax,'axes')
        return;
    end
    cp = get(ax,'CurrentPoint');
    if isempty(cp) || ~isfinite(cp(1,1))
        return;
    end
    xl = xlim(ax);
    t = max(min(xl),min(max(xl),double(cp(1,1))));
    seek_shared_movie_time(tuner_fig,t);
end

function stop_metrics_cursor_drag(tuner_fig,results_fig)
    if isempty(results_fig) || ~isgraphics(results_fig)
        return;
    end
    drag_metrics_cursor(tuner_fig,results_fig);
    old_motion = [];
    old_up = [];
    if isappdata(results_fig,'metrics_cursor_old_motion')
        old_motion = getappdata(results_fig,'metrics_cursor_old_motion');
    end
    if isappdata(results_fig,'metrics_cursor_old_up')
        old_up = getappdata(results_fig,'metrics_cursor_old_up');
    end
    set(results_fig,'WindowButtonMotionFcn',old_motion);
    set(results_fig,'WindowButtonUpFcn',old_up);
    if isappdata(results_fig,'metrics_cursor_drag_axis')
        rmappdata(results_fig,'metrics_cursor_drag_axis');
    end
    if isappdata(results_fig,'metrics_cursor_old_motion')
        rmappdata(results_fig,'metrics_cursor_old_motion');
    end
    if isappdata(results_fig,'metrics_cursor_old_up')
        rmappdata(results_fig,'metrics_cursor_old_up');
    end
    if ~isempty(tuner_fig) && ishghandle(tuner_fig)
        mark_manual_movie_seek(tuner_fig);
    end
end


function valid_cells = get_valid_cells_from_selection_summary(summary,nCells)
    valid_cells = zeros(0,1);
    if nargin < 2 || isempty(nCells), nCells = 0; end
    if isstruct(summary) && isfield(summary,'effective_status') && ...
            numel(summary.effective_status) == nCells
        valid_cells = find(double(summary.effective_status(:)) == +1);
        return;
    end
    if isstruct(summary) && isfield(summary,'valid_cells') && ...
            ~isempty(summary.valid_cells)
        ids = round(double(summary.valid_cells(:)));
        valid_cells = unique(ids(isfinite(ids) & ids>=1 & ids<=nCells),'stable');
    end
end
function value = strip_selection_summary_temporal_fields(value)
    % selection_summary ne contient que l'état persistant de sélection.
    % Supprimer aussi les anciens champs liés à l'affichage/population
    % active du tuner afin qu'ils ne soient jamais restaurés.
    obsolete = {'include_stims','results_include_stims', ...
        'data_include_stims','n_frames_full','n_frames_saved', ...
        'n_frames_data','selected_signal','active_indices', ...
        'comment_modified','recording_keep_modified'};
    if iscell(value)
        for ii = 1:numel(value)
            value{ii} = ...
                strip_selection_summary_temporal_fields(value{ii});
        end
    elseif isstruct(value)
        fields = intersect(fieldnames(value),obsolete);
        if ~isempty(fields)
            value = rmfield(value,fields);
        end
    end
end

function x = tuner_display_trace(x,opts)
    x = double(x(:).');
    if strcmp(opts.detection_mode,'deconvolution')
        % Smooth finite runs separately so gaps remain gaps on the plot.
        edges = diff([false isfinite(x) false]);
        starts = find(edges == 1);
        stops = find(edges == -1) - 1;
        for k = 1:numel(starts)
            frames = starts(k):stops(k);
            if numel(frames) > opts.savgol_poly
                x(frames) = savgol_transform(x(frames),opts);
            end
        end
    end
end
