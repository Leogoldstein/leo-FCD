function [selected_groups, animal_date_list] = folder_selection( ...
    choices, group_order, dataFolders_by_group, selected_groups, ...
    automatic_selection, include_electroporated, age_group, treatment_status)

    root_path = 'D:\Imaging';

    if nargin < 4
        selected_groups = [];
    end

    TSeriesPaths    = {};
    ZSeriesPaths    = {};
    true_xml_paths  = {};
    suite2p_folders = {};
    Fallmat_paths   = {};

    % ==============================================================
    % Collecte de tous les chemins
    % ==============================================================
    for i = 1:numel(choices)

        choice = choices(i);
        dataFolders = dataFolders_by_group{i};

        if isempty(dataFolders)

            fprintf( ...
                'Group %d: no folders selected.\n', ...
                choice);

            continue;
        end

        switch choice

            case 1

                disp('Processing JM data...');

                [~, ~, ~, ~, ~, gcampdataFolders] = ...
                    preprocess_npy_files(dataFolders);

                nJM = ...
                    numel(gcampdataFolders);

                dataFolders_4col = ...
                    cell(nJM, 4);

                for j = 1:nJM

                    dataFolders_4col{j,1} = ...
                        gcampdataFolders{j};
                end

                Fallmat_paths = ...
                    concat_cell_matrices_4col( ...
                        Fallmat_paths, ...
                        dataFolders_4col);

            case {2,3,4}

                group_name = ...
                    group_order{choice};

                fprintf( ...
                    'Processing %s data...\n', ...
                    group_name);

                [ ...
                    suite2p_tmp, ...
                    TSeries_tmp, ...
                    ZSeries_tmp, ...
                    ~, ...
                    xml_tmp, ...
                    ~, ...
                    Fall_tmp ...
                ] = ...
                    find_suite2p_folders( ...
                        dataFolders);

                % ==================================================
                % TSeries : 4 colonnes
                % ==================================================
                TSeriesPaths = ...
                    concat_cell_matrices_4col( ...
                        TSeriesPaths, ...
                        force_4col(TSeries_tmp));

                % ==================================================
                % ZSeries : 1 seule colonne
                % ==================================================
                if isempty(ZSeriesPaths)

                    ZSeriesPaths = ...
                        ZSeries_tmp(:);

                else

                    ZSeriesPaths = ...
                        [ ...
                            ZSeriesPaths(:); ...
                            ZSeries_tmp(:) ...
                        ];
                end

                % ==================================================
                % XML : 5 colonnes
                % ==================================================
                true_xml_paths = ...
                    concat_cell_matrices_5col( ...
                        true_xml_paths, ...
                        force_5col(xml_tmp));

                % ==================================================
                % Suite2p : 4 colonnes
                % ==================================================
                suite2p_folders = ...
                    concat_cell_matrices_4col( ...
                        suite2p_folders, ...
                        force_4col(suite2p_tmp));

                % ==================================================
                % Fall.mat : 4 colonnes
                % ==================================================
                Fallmat_paths = ...
                    concat_cell_matrices_4col( ...
                        Fallmat_paths, ...
                        force_4col(Fall_tmp));
        end
    end

    % ==============================================================
    % Construction animal/date a partir des TSeries GCaMP
    % ==============================================================
    animal_date_list = ...
        create_animal_date_list( ...
            first_col_safe(TSeriesPaths), ...
            root_path);

    % ==============================================================
    % Construction selected_groups minimal
    % ==============================================================
    selected_groups_flat = ...
        build_selected_groups_minimal( ...
            animal_date_list, ...
            TSeriesPaths, ...
            ZSeriesPaths, ...
            true_xml_paths, ...
            suite2p_folders, ...
            Fallmat_paths);

    new_selected_groups = ...
        group_selected_groups_by_type( ...
            selected_groups_flat);

    % ==============================================================
    % Les dossiers Suite2p sont optionnels a ce stade.
    % Leur absence ne doit pas supprimer la selection.
    % ==============================================================
    if has_any_suite2p_in_selected_groups(new_selected_groups)

        [new_selected_groups, ~] = ...
            create_gcamp_output_folders( ...
                new_selected_groups);

    else

        fprintf('\n============================================\n');
        fprintf('AUCUN DOSSIER SUITE2P TROUVE\n');
        fprintf('============================================\n');
        fprintf([ ...
            'Les recordings sont conserves.\n' ...
            'gcamp_root et gcamp_output restent vides.\n' ...
            'Le pipeline peut continuer vers create_metadata.\n\n']);

        new_selected_groups = ...
            initialize_empty_gcamp_paths( ...
                new_selected_groups);
    end

    % ==============================================================
    % Construction des output folders
    %
    % paths.output_folders{m} =
    %
    %   ...\Summary plots\
    %       <mode>\
    %       Development|Adult\
    %       line\
    %       animal\
    %       date
    % ==============================================================
    type_names = ...
        fieldnames(new_selected_groups);

    root_folders = ...
        cell( ...
            numel(type_names), ...
            1);

    for t = 1:numel(type_names)

        current_type = ...
            type_names{t};

        root_folders{t} = ...
            fullfile( ...
                root_path, ...
                current_type);
    end

    new_selected_groups = ...
        build_output_folders( ...
            new_selected_groups, ...
            root_folders, ...
            automatic_selection, ...
            include_electroporated, ...
            age_group, ...
            treatment_status);

    % ==============================================================
    % Fusion avec selected_groups existant
    %
    % IMPORTANT : c'est ICI que tous les recordings sont realignes.
    % paths.TSeries(:,1) est l'identifiant canonique du recording.
    %
    % Apres cette etape, le meme indice m correspond au meme recording
    % dans paths, data et metadata. Les fonctions motion/stim ne doivent
    % donc plus effectuer leur propre realignement.
    % ==============================================================
    % Pour les animaux traites, la separation before/after se fait
    % APRES create_gcamp_output_folders et build_output_folders : ces
    % fonctions continuent ainsi a recevoir la structure habituelle.
    %
    % treatment_status est defini PAR TYPE dans
    % select_data_folders_by_group :
    %   treatment_status.FCD = 'treated';
    %   treatment_status.SHAM = ...;
    % Il faut donc traiter chaque type independamment.
    previous_selected_groups = selected_groups;
    selected_groups = struct();

    for t = 1:numel(type_names)

        current_type = type_names{t};

        new_for_type = struct();
        new_for_type.(current_type) = ...
            new_selected_groups.(current_type);

        old_for_type = struct();
        if isstruct(previous_selected_groups) && ...
                isfield(previous_selected_groups, current_type)

            old_for_type.(current_type) = ...
                previous_selected_groups.(current_type);
        else
            old_for_type.(current_type) = struct([]);
        end

        if is_treated_type(treatment_status, current_type)

            result = ...
                update_selected_groups_by_treatment( ...
                    old_for_type, new_for_type);
        else

            % Une ancienne selection en before/after ne peut pas etre
            % utilisee telle quelle par la fusion de groupes plats.
            % Cette situation peut survenir si le mode change entre
            % deux appels du pipeline.
            old_value = old_for_type.(current_type);
            if isstruct(old_value) && isscalar(old_value) && ...
                    ~isfield(old_value, 'animal') && ...
                    (isfield(old_value, 'before') || ...
                     isfield(old_value, 'after') || ...
                     isfield(old_value, 'unclassified'))

                warning('folder_selection:TreatmentModeChanged', ...
                    ['Le type %s n''est plus selectionne en mode treated : ' ...
                     'reconstruction de la structure plate.'], ...
                    current_type);
                old_for_type.(current_type) = struct([]);
            end

            result = ...
                update_selected_groups_in_place( ...
                    old_for_type, new_for_type);
        end

        selected_groups.(current_type) = ...
            result.(current_type);
    end
end


% =====================================================================
% Lecture de treatment_status, compatible avec un statut par type
% =====================================================================

function tf = is_treated_type(treatment_status, current_type)

    tf = false;

    if isstruct(treatment_status)
        if ~isfield(treatment_status, current_type)
            return;
        end
        value = treatment_status.(current_type);
    else
        % Compatibilite avec les anciens appels utilisant un seul statut.
        value = treatment_status;
    end

    if iscell(value)
        if isempty(value)
            return;
        end
        value = value{1};
    end

    if isempty(value)
        return;
    end

    if ischar(value) || isstring(value) || iscategorical(value)
        tf = any(strcmpi(strtrim(string(value)), "treated"), 'all');
    end
end


% =====================================================================
% Organisation des animaux traites par phase (before / after)
% =====================================================================

function selected_groups = update_selected_groups_by_treatment( ...
        old_selected_groups, new_selected_groups)

    % Exemples de sortie :
    % selected_groups.FCD.before(k)
    % selected_groups.FCD.after(k)
    %
    % Chaque animal peut figurer dans les deux branches : seuls ses
    % recordings de la phase concernee y sont presents.
    % Un chemin sans dossier before/after est conserve dans
    % .unclassified avec un avertissement (aucune perte de donnees).

    if ~isstruct(new_selected_groups) || ...
            isempty(fieldnames(new_selected_groups))

        selected_groups = old_selected_groups;
        return;
    end

    new_by_phase = ...
        split_groups_by_tseries_treatment(new_selected_groups);

    % Compatible avec un ancien selected_groups plat OU deja subdivise.
    old_by_phase = ...
        ensure_groups_split_by_treatment(old_selected_groups);

    selected_groups = struct();
    type_names = fieldnames(new_by_phase);

    for t = 1:numel(type_names)

        type_name = type_names{t};
        phase_names = fieldnames(new_by_phase.(type_name));

        for p = 1:numel(phase_names)

            phase_name = phase_names{p};
            new_flat = struct();
            new_flat.(type_name) = ...
                new_by_phase.(type_name).(phase_name);

            old_flat = struct();
            if isfield(old_by_phase, type_name) && ...
                    isfield(old_by_phase.(type_name), phase_name)

                old_flat.(type_name) = ...
                    old_by_phase.(type_name).(phase_name);
            else
                old_flat.(type_name) = struct([]);
            end

            % Reutilise le mapping TSeries existant pour realigner
            % paths, data et metadata, independamment pour chaque phase.
            merged = ...
                update_selected_groups_in_place(old_flat, new_flat);

            selected_groups.(type_name).(phase_name) = ...
                merged.(type_name);
        end
    end
end


function by_phase = ensure_groups_split_by_treatment(groups)

    by_phase = struct();

    if ~isstruct(groups) || isempty(fieldnames(groups))
        return;
    end

    type_names = fieldnames(groups);

    for t = 1:numel(type_names)

        type_name = type_names{t};
        value = groups.(type_name);

        if isstruct(value) && isscalar(value) && ...
                ~isfield(value, 'animal') && ...
                (isfield(value, 'before') || ...
                 isfield(value, 'after') || ...
                 isfield(value, 'unclassified'))

            % Ancienne structure deja subdivisee.
            by_phase.(type_name) = value;

        else

            % Ancienne structure de la forme selected_groups.FCD(k).
            one_type = struct();
            one_type.(type_name) = value;
            split = split_groups_by_tseries_treatment(one_type);
            by_phase.(type_name) = split.(type_name);
        end
    end
end


function by_phase = split_groups_by_tseries_treatment(groups)

    by_phase = struct();

    if ~isstruct(groups) || isempty(fieldnames(groups))
        return;
    end

    type_names = fieldnames(groups);

    for t = 1:numel(type_names)

        type_name = type_names{t};
        by_phase.(type_name) = struct();
        animals = groups.(type_name);

        for k = 1:numel(animals)

            animal = animals(k);
            nRecords = get_recording_count(animal);
            tseries = get_path_matrix(animal, 'TSeries', nRecords, 4);
            phase_for_recording = strings(nRecords, 1);

            for r = 1:nRecords

                % Seule la premiere colonne (GCaMP) fait foi.
                path = force_char_path(get_cell_safe(tseries, r, 1));
                phase_for_recording(r) = treatment_phase_from_tseries(path);
            end

            phases = {'before', 'after', 'unclassified'};

            for p = 1:numel(phases)

                phase_name = phases{p};
                idx = find(phase_for_recording == string(phase_name));

                if isempty(idx)
                    continue;
                end

                if strcmp(phase_name, 'unclassified')
                    warning('folder_selection:MissingTreatmentPhase', ...
                        ['Animal %s : %d TSeries sans dossier before/after. ' ...
                         'Enregistrements conserves dans %s.unclassified.'], ...
                        animal.animal, numel(idx), type_name);
                end

                phase_animal = subset_animal_recordings(animal, idx);

                if ~isfield(by_phase.(type_name), phase_name) || ...
                        isempty(by_phase.(type_name).(phase_name))

                    by_phase.(type_name).(phase_name) = phase_animal;

                else

                    existing = by_phase.(type_name).(phase_name);
                    [existing, phase_animal] = ...
                        harmonize_struct_fields_for_append( ...
                            existing, phase_animal);

                    existing(end+1,1) = phase_animal;
                    by_phase.(type_name).(phase_name) = existing;
                end
            end
        end
    end
end


function phase = treatment_phase_from_tseries(tseries_path)

    phase = "unclassified";

    if isempty(tseries_path)
        return;
    end

    % Detection sur le nom EXACT du dossier parent de TSeries,
    % independamment des majuscules / minuscules.
    tseries_path = char(normalize_one_path(tseries_path));
    [parent_folder, ~] = fileparts(tseries_path);
    [~, parent_name] = fileparts(parent_folder);

    if strcmpi(parent_name, 'before')
        phase = "before";
    elseif strcmpi(parent_name, 'after')
        phase = "after";
    end
end


function out = subset_animal_recordings(animal, indices)

    % Selectionner LES MEMES lignes dans tous les champs par recording.
    % Cela evite de dissocier paths.TSeries, dates/ages, data, metadata.
    indices = indices(:);
    nOld = get_recording_count(animal);
    nNew = numel(indices);
    out = animal;

    % Un seul recording : ne jamais reduire une matrice 1x4 TSeries
    % (ou 1x5 XML) a sa seule premiere colonne.
    if nOld == 1 && isequal(indices, 1)
        return;
    end

    fields = fieldnames(animal);

    for f = 1:numel(fields)

        fn = fields{f};

        if strcmp(fn, 'dates') || strcmp(fn, 'ages')
            values = get_group_vector(animal, fn, nOld);
            out.(fn) = values(indices);

        elseif strcmp(fn, 'paths') || ...
                strcmp(fn, 'data') || strcmp(fn, 'metadata')

            value = animal.(fn);
            if isstruct(value)
                out.(fn) = ...
                    subset_struct_for_current_selection( ...
                        value, indices, nOld, nNew);
            end

        elseif is_recording_indexed_cell(animal.(fn), nOld)
            out.(fn) = subset_recording_cell( ...
                animal.(fn), indices, nNew, nOld);
        end
    end
end


% =====================================================================
% Construction selected_groups minimal
% =====================================================================

function selected_groups = build_selected_groups_minimal( ...
    animal_date_list, ...
    TSeriesPaths, ...
    ZSeriesPaths, ...
    true_xml_paths, ...
    suite2p_folders, ...
    Fallmat_paths)

    if isempty(animal_date_list)
        selected_groups = struct([]);
        return;
    end

    if istable(animal_date_list)

        T = animal_date_list;

    elseif iscell(animal_date_list)

        if size(animal_date_list, 2) == 6

            T = cell2table( ...
                animal_date_list, ...
                'VariableNames', ...
                {'type','line','animal','date','age','sex'});

        elseif size(animal_date_list, 2) == 7

            T = cell2table( ...
                animal_date_list, ...
                'VariableNames', ...
                {'type','line','animal','date','age','sex','birth_date'});

        else

            error( ...
                ['animal_date_list doit avoir 6 ou 7 colonnes. ' ...
                 'Trouve : %d colonnes.'], ...
                size(animal_date_list, 2));
        end

    elseif isstruct(animal_date_list)

        T = struct2table(animal_date_list);

        if ismember('animal_type', T.Properties.VariableNames) && ...
                ~ismember('type', T.Properties.VariableNames)

            T.type = ...
                T.animal_type;
        end

    else

        error('Format non supporte pour animal_date_list.');
    end

    vars = ...
        T.Properties.VariableNames;

    for i = 1:numel(vars)

        if iscell(T.(vars{i}))
            T.(vars{i}) = string(T.(vars{i}));
        end
    end

    requiredVars = ...
        {'type','line','animal','date','sex'};

    for i = 1:numel(requiredVars)

        if ~ismember(requiredVars{i}, T.Properties.VariableNames)

            error( ...
                'animal_date_list doit contenir la colonne "%s".', ...
                requiredVars{i});
        end
    end

    if ~ismember('age', T.Properties.VariableNames)
        T.age = repmat("", height(T), 1);
    end

    if ~ismember('birth_date', T.Properties.VariableNames)
        T.birth_date = repmat("", height(T), 1);
    end

    group_keys = ...
        T.type + "|" + T.line + "|" + T.animal;

    [unique_keys, ~, key_idx] = ...
        unique(group_keys, 'stable');

    nGroups = ...
        numel(unique_keys);

    empty_group = struct( ...
        'animal', '', ...
        'type', '', ...
        'line', '', ...
        'sex', '', ...
        'dates', {{}}, ...
        'ages', {{}}, ...
        'paths', struct( ...
            'animal', '', ...
            'date', {{}}, ...
            'TSeries', {cell(0,4)}, ...
            'ZSeries', {cell(0,1)}, ...
            'xml', {cell(0,5)}, ...
            'suite2p', {cell(0,4)}, ...
            'fallmat', {cell(0,4)}));

    selected_groups = ...
        repmat(empty_group, nGroups, 1);

    for k = 1:nGroups

        idx = ...
            find(key_idx == k);

        firstRow = ...
            idx(1);

        type_value = ...
            char(T.type(firstRow));

        line_name = ...
            char(T.line(firstRow));

        animal_id = ...
            char(T.animal(firstRow));

        sex_value = ...
            char(T.sex(firstRow));

        animal = ...
            animal_id;

        animal_path = ...
            infer_animal_path_from_tseries( ...
                TSeriesPaths, ...
                idx);

        dates_group = ...
            cellstr(T.date(idx));

        ages = ...
            cellstr(T.age(idx));

        dates = ...
            cell(numel(idx),1);

        date_group_path = ...
            cell(numel(idx),1);

        for j = 1:numel(idx)

            this_tseries = ...
                get_cell_safe( ...
                    TSeriesPaths, ...
                    idx(j), ...
                    1);

            if ~isempty(this_tseries)

                this_tseries = ...
                    force_char_path(this_tseries);

                tseries_parent = ...
                    fileparts(this_tseries);

                [parent_path, parent_name] = ...
                    fileparts(tseries_parent);

                if strcmpi(parent_name, 'before') || ...
                        strcmpi(parent_name, 'after')

                    % Exemple :
                    % ...\2469\10-06-2026\after\TSeries...
                    % La vraie date est : ...\2469\10-06-2026
                    date_path = ...
                        parent_path;

                else

                    % Structure classique :
                    % ...\2469\10-06-2026\TSeries...
                    date_path = ...
                        tseries_parent;
                end

                date_group_path{j} = ...
                    date_path;

                [~, date_name] = ...
                    fileparts(date_path);

                dates{j} = ...
                    date_name;

            elseif ~isempty(animal_path) && ...
                    ~isempty(dates_group{j})

                date_group_path{j} = ...
                    fullfile( ...
                        animal_path, ...
                        dates_group{j});

                [~, date_name] = ...
                    fileparts( ...
                        force_char_path( ...
                            date_group_path{j}));

                dates{j} = ...
                    date_name;

            else

                date_group_path{j} = '';
                dates{j} = dates_group{j};
            end
        end

        selected_groups(k).animal = animal;
        selected_groups(k).type   = type_value;
        selected_groups(k).line   = line_name;
        selected_groups(k).sex    = sex_value;
        selected_groups(k).dates  = dates;
        selected_groups(k).ages   = ages;

        selected_groups(k).paths.animal = ...
            animal_path;

        selected_groups(k).paths.date = ...
            date_group_path;

        selected_groups(k).paths.TSeries = ...
            subset_rows_safe_4col( ...
                TSeriesPaths, ...
                idx);

        selected_groups(k).paths.ZSeries = ...
            subset_rows_safe_1col( ...
                ZSeriesPaths, ...
                idx);

        selected_groups(k).paths.xml = ...
            subset_rows_safe_5col( ...
                true_xml_paths, ...
                idx);

        selected_groups(k).paths.suite2p = ...
            subset_rows_safe_4col( ...
                suite2p_folders, ...
                idx);

        selected_groups(k).paths.fallmat = ...
            subset_rows_safe_4col( ...
                Fallmat_paths, ...
                idx);
    end
end


% =====================================================================
% Mise a jour selected_groups existant
%
% CENTRALISATION DU REALIGNEMENT :
%   - paths.TSeries(:,1) = identifiant canonique du recording ;
%   - XML GCaMP utilise uniquement en fallback ;
%   - un seul old_indices est ensuite applique a paths/data/metadata ;
%   - motion et stim n'ont plus a realigner leurs propres donnees.
% =====================================================================

function selected_groups = update_selected_groups_in_place( ...
        old_selected_groups, ...
        new_selected_groups)

    % ==========================================================
    % IMPORTANT :
    % l'absence de Suite2p / gcamp_output / fallmat ne signifie
    % pas qu'aucun recording n'a ete selectionne.
    % ==========================================================
    if nargin < 2 || ...
            ~isstruct(new_selected_groups) || ...
            isempty(fieldnames(new_selected_groups))

        if nargin >= 1 && ...
                isstruct(old_selected_groups) && ...
                ~isempty(fieldnames(old_selected_groups))

            selected_groups = ...
                old_selected_groups;

            fprintf([ ...
                '\nAucun nouveau groupe a fusionner : ' ...
                'selected_groups existant conserve.\n']);

        else

            selected_groups = ...
                struct();

            fprintf('\nAucun groupe disponible.\n');
        end

        return;
    end

    selected_groups = ...
        struct();

    selected_type_names = ...
        fieldnames(new_selected_groups);

    for t = 1:numel(selected_type_names)

        current_type = ...
            selected_type_names{t};

        current_new_groups = ...
            new_selected_groups.(current_type);

        current_output_groups = ...
            struct([]);

        if isfield(old_selected_groups, current_type)

            current_old_groups = ...
                old_selected_groups.(current_type);

        else

            current_old_groups = ...
                struct([]);
        end

        for k = 1:numel(current_new_groups)

            selection_group = ...
                current_new_groups(k);

            old_idx = ...
                find_matching_group( ...
                    current_old_groups, ...
                    selection_group);

            if isempty(old_idx)

                final_group = ...
                    selection_group;

                fprintf([ ...
                    'Nouveau groupe conserve : ' ...
                    '%s | %s | %s | %d recording(s)\n'], ...
                    final_group.type, ...
                    final_group.line, ...
                    final_group.animal, ...
                    get_recording_count(final_group));

            else

                old_group = ...
                    current_old_groups(old_idx);

                final_group = ...
                    keep_group_current_selection( ...
                        old_group, ...
                        selection_group);

                fprintf([ ...
                    'Groupe realigne sur la selection : ' ...
                    '%s | %s | %s | %d recording(s)\n'], ...
                    final_group.type, ...
                    final_group.line, ...
                    final_group.animal, ...
                    get_recording_count(final_group));
            end

            if isempty(current_output_groups)

                current_output_groups = ...
                    final_group;

            else

                [current_output_groups, final_group] = ...
                    harmonize_struct_fields_for_append( ...
                        current_output_groups, ...
                        final_group);

                current_output_groups(end+1,1) = ...
                    final_group;
            end
        end

        selected_groups.(current_type) = ...
            current_output_groups;
    end
end


% =====================================================================
% Realignement d'un animal sur la selection courante
% =====================================================================

function final_group = keep_group_current_selection( ...
        old_group, ...
        new_group)

    nOld = ...
        get_recording_count(old_group);

    nNew = ...
        get_recording_count(new_group);

    old_indices = ...
        zeros(nNew,1);

    used_old = ...
        false(nOld,1);

    % ==========================================================
    % Une seule correspondance ancien -> nouveau est construite.
    % Elle sera reutilisee pour TOUTES les branches du groupe.
    % ==========================================================
    for j = 1:nNew

        idx = ...
            find_matching_recording( ...
                old_group, ...
                new_group, ...
                j, ...
                used_old);

        if ~isempty(idx)

            old_indices(j) = ...
                idx;

            used_old(idx) = ...
                true;
        end
    end

    % La structure finale suit exactement la selection courante.
    final_group = ...
        new_group;

    % ==========================================================
    % Champs top-level supplementaires
    % ==========================================================
    old_fields = ...
        fieldnames(old_group);

    protected_fields = { ...
        'animal', ...
        'type', ...
        'line', ...
        'sex', ...
        'dates', ...
        'ages', ...
        'paths', ...
        'data', ...
        'metadata'};

    for f = 1:numel(old_fields)

        fn = ...
            old_fields{f};

        if any(strcmp(fn, protected_fields))
            continue;
        end

        old_value = ...
            old_group.(fn);

        if is_recording_indexed_cell(old_value, nOld)

            final_group.(fn) = ...
                subset_recording_cell( ...
                    old_value, ...
                    old_indices, ...
                    nNew, ...
                    nOld);

        elseif ~isfield(final_group, fn) || ...
                isempty(final_group.(fn))

            final_group.(fn) = ...
                old_value;
        end
    end

    % ==========================================================
    % Paths
    %
    % Les nouveaux chemins ont priorite. Les anciens chemins sont
    % uniquement realignes puis utilises pour completer les champs
    % encore absents de la selection actuelle.
    % ==========================================================
    final_group.paths = ...
        merge_paths_for_current_selection( ...
            old_group, ...
            new_group, ...
            old_indices, ...
            nOld, ...
            nNew);

    % ==========================================================
    % Dates / ages
    % ==========================================================
    final_group.dates = ...
        merge_group_vector( ...
            old_group, ...
            new_group, ...
            'dates', ...
            old_indices, ...
            nOld, ...
            nNew);

    final_group.ages = ...
        merge_group_vector( ...
            old_group, ...
            new_group, ...
            'ages', ...
            old_indices, ...
            nOld, ...
            nNew);

    % ==========================================================
    % Data
    %
    % C'est ici que motion, stim, gcamp_plane, electroporated_plane,
    % combined_plane, etc. sont TOUS realignes avec le meme mapping.
    % ==========================================================
    if isfield(old_group, 'data') && ...
            isstruct(old_group.data) && ...
            ~isempty(old_group.data)

        final_group.data = ...
            subset_struct_for_current_selection( ...
                old_group.data, ...
                old_indices, ...
                nOld, ...
                nNew);
    end

    % ==========================================================
    % Metadata
    %
    % Meme realignement par recording. create_metadata peut ensuite
    % les reconstruire dans ton pipeline actuel, mais la structure reste
    % coherente des la sortie de folder_selection.
    % ==========================================================
    if isfield(old_group, 'metadata') && ...
            isstruct(old_group.metadata) && ...
            ~isempty(old_group.metadata)

        final_group.metadata = ...
            subset_struct_for_current_selection( ...
                old_group.metadata, ...
                old_indices, ...
                nOld, ...
                nNew);
    end
end


% =====================================================================
% Correspondance entre recordings
% =====================================================================

function idx = find_matching_recording( ...
        old_group, ...
        new_group, ...
        new_idx, ...
        used_old)

    idx = [];

    nOld = ...
        get_recording_count(old_group);

    nNew = ...
        get_recording_count(new_group);

    if nOld == 0 || ...
            new_idx < 1 || ...
            new_idx > nNew

        return;
    end

    % ==========================================================
    % 1. TSeries GCaMP : identifiant canonique du recording
    % ==========================================================
    old_tseries = ...
        get_path_matrix( ...
            old_group, ...
            'TSeries', ...
            nOld, ...
            4);

    new_tseries = ...
        get_path_matrix( ...
            new_group, ...
            'TSeries', ...
            nNew, ...
            4);

    new_tseries_path = ...
        normalize_one_path( ...
            get_cell_safe( ...
                new_tseries, ...
                new_idx, ...
                1));

    if new_tseries_path ~= ""

        for i = 1:nOld

            if used_old(i)
                continue;
            end

            old_path = ...
                normalize_one_path( ...
                    get_cell_safe( ...
                        old_tseries, ...
                        i, ...
                        1));

            if old_path ~= "" && ...
                    old_path == new_tseries_path

                idx = ...
                    i;

                return;
            end
        end
    end

    % ==========================================================
    % 2. Fallback XML GCaMP
    % ==========================================================
    old_xml = ...
        get_path_matrix( ...
            old_group, ...
            'xml', ...
            nOld, ...
            5);

    new_xml = ...
        get_path_matrix( ...
            new_group, ...
            'xml', ...
            nNew, ...
            5);

    new_xml_path = ...
        normalize_one_path( ...
            get_cell_safe( ...
                new_xml, ...
                new_idx, ...
                1));

    if new_xml_path ~= ""

        for i = 1:nOld

            if used_old(i)
                continue;
            end

            old_path = ...
                normalize_one_path( ...
                    get_cell_safe( ...
                        old_xml, ...
                        i, ...
                        1));

            if old_path ~= "" && ...
                    old_path == new_xml_path

                idx = ...
                    i;

                return;
            end
        end
    end

    % Sinon : nouveau recording -> idx reste vide.
end


% =====================================================================
% Correspondance entre groupes animaux
% =====================================================================

function idx = find_matching_group( ...
        old_groups, ...
        new_group)

    idx = [];

    if isempty(old_groups)
        return;
    end

    new_type = ...
        string(new_group.type);

    new_line = ...
        string(new_group.line);

    new_animal = ...
        string(new_group.animal);

    new_path = "";

    if isfield(new_group,'paths') && ...
            isstruct(new_group.paths) && ...
            isfield(new_group.paths,'animal') && ...
            ~isempty(new_group.paths.animal)

        new_path = ...
            normalize_one_path( ...
                new_group.paths.animal);
    end

    for j = 1:numel(old_groups)

        old_type = ...
            string(old_groups(j).type);

        old_line = ...
            string(old_groups(j).line);

        old_animal = ...
            string(old_groups(j).animal);

        old_path = "";

        if isfield(old_groups(j),'paths') && ...
                isstruct(old_groups(j).paths) && ...
                isfield(old_groups(j).paths,'animal') && ...
                ~isempty(old_groups(j).paths.animal)

            old_path = ...
                normalize_one_path( ...
                    old_groups(j).paths.animal);
        end

        same_identity = ...
            old_type == new_type && ...
            old_line == new_line && ...
            old_animal == new_animal;

        same_path = ...
            old_path == new_path || ...
            old_path == "" || ...
            new_path == "";

        if same_identity && same_path

            idx = ...
                j;

            return;
        end
    end
end


% =====================================================================
% Fusion des paths
% =====================================================================

function final_paths = merge_paths_for_current_selection( ...
        old_group, ...
        new_group, ...
        old_indices, ...
        nOld, ...
        nNew)

    if isfield(new_group, 'paths') && ...
            isstruct(new_group.paths)

        final_paths = ...
            new_group.paths;

    else

        final_paths = ...
            struct();
    end

    if ~isfield(old_group, 'paths') || ...
            ~isstruct(old_group.paths)

        return;
    end

    old_path_fields = ...
        fieldnames(old_group.paths);

    if isfield(new_group, 'paths') && ...
            isstruct(new_group.paths)

        new_path_fields = ...
            fieldnames(new_group.paths);

    else

        new_path_fields = {};
    end

    all_path_fields = ...
        unique( ...
            [old_path_fields; new_path_fields], ...
            'stable');

    for f = 1:numel(all_path_fields)

        fn = ...
            all_path_fields{f};

        old_exists = ...
            isfield(old_group.paths, fn);

        new_exists = ...
            isfield(new_group, 'paths') && ...
            isstruct(new_group.paths) && ...
            isfield(new_group.paths, fn);

        if old_exists
            old_value = old_group.paths.(fn);
        else
            old_value = [];
        end

        if new_exists
            new_value = new_group.paths.(fn);
        else
            new_value = [];
        end

        if strcmp(fn, 'animal')

            if ~isempty(new_value)

                final_paths.(fn) = ...
                    new_value;

            elseif ~isempty(old_value)

                final_paths.(fn) = ...
                    old_value;

            else

                final_paths.(fn) = '';
            end

            continue;
        end

        old_is_indexed = ...
            is_recording_indexed_cell( ...
                old_value, ...
                nOld);

        new_is_indexed = ...
            is_recording_indexed_cell( ...
                new_value, ...
                nNew);

        if old_is_indexed || new_is_indexed

            nCols = ...
                max([ ...
                    get_cell_column_count(old_value), ...
                    get_cell_column_count(new_value), ...
                    1]);

            old_matrix = ...
                resize_cell_matrix( ...
                    force_cell_matrix(old_value), ...
                    nOld, ...
                    nCols);

            new_matrix = ...
                resize_cell_matrix( ...
                    force_cell_matrix(new_value), ...
                    nNew, ...
                    nCols);

            merged_value = ...
                cell(nNew, nCols);

            for j = 1:nNew

                source_idx = ...
                    old_indices(j);

                if source_idx > 0 && ...
                        source_idx <= nOld

                    merged_value(j,:) = ...
                        old_matrix(source_idx,:);
                end

                % La selection courante a toujours priorite.
                for c = 1:nCols

                    if ~isempty(new_matrix{j,c})

                        merged_value{j,c} = ...
                            new_matrix{j,c};
                    end
                end
            end

            final_paths.(fn) = ...
                merged_value;

        elseif new_exists && ...
                ~isempty(new_value)

            final_paths.(fn) = ...
                new_value;

        elseif old_exists

            final_paths.(fn) = ...
                old_value;
        end
    end
end


% =====================================================================
% Realignement recursif data / metadata
% =====================================================================

function new_struct = subset_struct_for_current_selection( ...
        old_struct, ...
        old_indices, ...
        nOld, ...
        nNew)

    if isempty(old_struct) || ...
            ~isstruct(old_struct)

        new_struct = ...
            old_struct;

        return;
    end

    % ==========================================================
    % Structure array directement indexee par recording
    % ==========================================================
    if ~isscalar(old_struct) && ...
            numel(old_struct) == nOld

        template = ...
            empty_struct_like( ...
                old_struct(1));

        new_struct = ...
            repmat( ...
                template, ...
                nNew, ...
                1);

        for j = 1:nNew

            source_idx = ...
                old_indices(j);

            if source_idx > 0 && ...
                    source_idx <= nOld

                new_struct(j,1) = ...
                    old_struct(source_idx);
            end
        end

        return;
    end

    % ==========================================================
    % Structure scalaire contenant des champs indexes
    % ==========================================================
    new_struct = ...
        struct();

    struct_fields = ...
        fieldnames(old_struct);

    for f = 1:numel(struct_fields)

        fn = ...
            struct_fields{f};

        old_value = ...
            old_struct.(fn);

        if isstruct(old_value)

            new_struct.(fn) = ...
                subset_struct_for_current_selection( ...
                    old_value, ...
                    old_indices, ...
                    nOld, ...
                    nNew);

        elseif is_recording_indexed_cell( ...
                old_value, ...
                nOld)

            new_struct.(fn) = ...
                subset_recording_cell( ...
                    old_value, ...
                    old_indices, ...
                    nNew, ...
                    nOld);

        else

            new_struct.(fn) = ...
                old_value;
        end
    end
end


function out = subset_recording_cell( ...
        C, ...
        old_indices, ...
        nNew, ...
        nOld)

    if isempty(C)

        out = ...
            cell(nNew,1);

        return;
    end

    if ~iscell(C)

        out = ...
            C;

        return;
    end

    % Une matrice 1x4 avec UN seul recording represente quatre
    % colonnes du meme recording (ex. TSeries), pas quatre recordings.
    if nargin >= 4 && nOld == 1 && size(C,1) == 1

        out = cell(nNew, size(C,2));
        for j = 1:nNew
            if old_indices(j) == 1
                out(j,:) = C(1,:);
            end
        end
        return;
    end

    % Sinon, un vecteur ligne peut representer un element par recording.
    if size(C,1) == 1 && ...
            size(C,2) > 1

        C_work = ...
            C(:);

        out_work = ...
            cell(nNew,1);

        for j = 1:nNew

            source_idx = ...
                old_indices(j);

            if source_idx > 0 && ...
                    source_idx <= numel(C_work)

                out_work{j} = ...
                    C_work{source_idx};
            end
        end

        out = ...
            out_work.';

        return;
    end

    nCols = ...
        size(C,2);

    out = ...
        cell(nNew,nCols);

    for j = 1:nNew

        source_idx = ...
            old_indices(j);

        if source_idx > 0 && ...
                source_idx <= size(C,1)

            out(j,:) = ...
                C(source_idx,:);
        end
    end
end


% =====================================================================
% Dates / ages
% =====================================================================

function final_values = merge_group_vector( ...
        old_group, ...
        new_group, ...
        fieldName, ...
        old_indices, ...
        nOld, ...
        nNew)

    new_values = ...
        get_group_vector( ...
            new_group, ...
            fieldName, ...
            nNew);

    old_values = ...
        get_group_vector( ...
            old_group, ...
            fieldName, ...
            nOld);

    final_values = ...
        cell(nNew,1);

    for j = 1:nNew

        if j <= numel(new_values) && ...
                ~isempty(new_values{j})

            final_values{j} = ...
                new_values{j};

        elseif old_indices(j) > 0 && ...
                old_indices(j) <= numel(old_values)

            final_values{j} = ...
                old_values{old_indices(j)};
        end
    end
end


% =====================================================================
% Helpers structures / dimensions
% =====================================================================

function n = get_recording_count(group)

    counts = 0;

    if isfield(group, 'dates') && ...
            iscell(group.dates)

        counts(end+1) = ... %#ok<AGROW>
            numel(group.dates);
    end

    if isfield(group, 'ages') && ...
            iscell(group.ages)

        counts(end+1) = ... %#ok<AGROW>
            numel(group.ages);
    end

    if isfield(group, 'paths') && ...
            isstruct(group.paths)

        fields = { ...
            'date', ...
            'TSeries', ...
            'ZSeries', ...
            'xml', ...
            'suite2p', ...
            'fallmat', ...
            'gcamp_output', ...
            'gcamp_root', ...
            'output_folders', ...
            'camera'};

        for i = 1:numel(fields)

            fn = ...
                fields{i};

            if isfield(group.paths, fn) && ...
                    iscell(group.paths.(fn))

                counts(end+1) = ... %#ok<AGROW>
                    size(group.paths.(fn),1);
            end
        end
    end

    n = ...
        max(counts);
end


function tf = is_recording_indexed_cell( ...
        value, ...
        nRecordings)

    tf = false;

    if ~iscell(value) || ...
            nRecordings <= 0

        return;
    end

    tf = ...
        size(value,1) == nRecordings || ...
        (size(value,1) == 1 && ...
         size(value,2) == nRecordings);
end


function nCols = get_cell_column_count(value)

    if isempty(value) || ...
            ~iscell(value)

        nCols = 0;
        return;
    end

    nCols = ...
        size(value,2);
end


function [A, b] = harmonize_struct_fields_for_append(A, b)

    if isempty(A)
        return;
    end

    fieldsA = ...
        fieldnames(A);

    fieldsB = ...
        fieldnames(b);

    all_fields = ...
        unique( ...
            [fieldsA; fieldsB], ...
            'stable');

    for i = 1:numel(all_fields)

        fn = ...
            all_fields{i};

        if ~isfield(A, fn)

            for j = 1:numel(A)
                A(j).(fn) = [];
            end
        end

        if ~isfield(b, fn)
            b.(fn) = [];
        end
    end

    A = ...
        orderfields(A, all_fields);

    b = ...
        orderfields(b, all_fields);
end


function S = empty_struct_like(template)

    S = ...
        template;

    fields = ...
        fieldnames(S);

    for f = 1:numel(fields)
        S.(fields{f}) = [];
    end
end


% =====================================================================
% Helpers paths / cellules
% =====================================================================

function C = get_path_matrix( ...
        group, ...
        fieldName, ...
        nRows, ...
        nCols)

    C = ...
        cell(nRows,nCols);

    if ~isfield(group,'paths') || ...
            ~isstruct(group.paths) || ...
            ~isfield(group.paths,fieldName)

        return;
    end

    C = ...
        resize_cell_matrix( ...
            force_cell_matrix( ...
                group.paths.(fieldName)), ...
            nRows, ...
            nCols);
end


function C = get_group_vector( ...
        group, ...
        fieldName, ...
        nRows)

    C = ...
        cell(nRows,1);

    if ~isfield(group,fieldName) || ...
            isempty(group.(fieldName))

        return;
    end

    value = ...
        group.(fieldName);

    if isstring(value)

        value = ...
            cellstr(value(:));

    elseif ischar(value)

        value = ...
            {value};

    elseif ~iscell(value)

        value = ...
            num2cell(value);
    end

    value = ...
        value(:);

    nCopy = ...
        min(numel(value),nRows);

    if nCopy > 0
        C(1:nCopy) = value(1:nCopy);
    end
end


function C = force_cell_matrix(C)

    if isempty(C)

        C = ...
            cell(0,1);

        return;
    end

    if isstring(C)

        C = ...
            cellstr(C);

    elseif ischar(C)

        C = ...
            {C};

    elseif ~iscell(C)

        C = ...
            num2cell(C);
    end
end


function C = resize_cell_matrix( ...
        C, ...
        nRows, ...
        nCols)

    C = ...
        force_cell_matrix(C);

    out = ...
        cell(nRows,nCols);

    nCopyRows = ...
        min(size(C,1),nRows);

    nCopyCols = ...
        min(size(C,2),nCols);

    if nCopyRows > 0 && ...
            nCopyCols > 0

        out(1:nCopyRows,1:nCopyCols) = ...
            C(1:nCopyRows,1:nCopyCols);
    end

    C = ...
        out;
end


function val = get_cell_safe( ...
        C, ...
        r, ...
        c)

    val = '';

    if isempty(C)
        return;
    end

    if size(C,1) >= r && ...
            size(C,2) >= c && ...
            ~isempty(C{r,c})

        val = ...
            C{r,c};
    end
end


function p = normalize_one_path(p)

    if isempty(p)

        p = "";
        return;
    end

    p = ...
        string(p);

    p = ...
        p(1);

    p = ...
        replace(p, '/', '\');

    p = ...
        strip(p);

    while strlength(p) > 0 && ...
            endsWith(p, '\')

        p = ...
            extractBefore( ...
                p, ...
                strlength(p));
    end
end


function out = force_char_path(in)

    if isempty(in)

        out = '';

    elseif ischar(in)

        out = in;

    elseif isstring(in)

        out = char(in(1));

    elseif iscell(in)

        if isempty(in)

            out = '';

        else

            out = ...
                force_char_path(in{1});
        end

    else

        out = ...
            char(string(in));
    end
end


function animal_path = infer_animal_path_from_tseries( ...
        TSeriesPaths, ...
        idx)

    animal_path = '';

    if isempty(TSeriesPaths) || ...
            isempty(idx)

        return;
    end

    firstPath = ...
        get_cell_safe( ...
            TSeriesPaths, ...
            idx(1), ...
            1);

    if isempty(firstPath)
        return;
    end

    firstPath = ...
        force_char_path(firstPath);

    tseries_parent = ...
        fileparts(firstPath);

    [parent_path, parent_name] = ...
        fileparts(tseries_parent);

    if strcmpi(parent_name, 'before') || ...
            strcmpi(parent_name, 'after')

        date_path = ...
            parent_path;

    else

        date_path = ...
            tseries_parent;
    end

    animal_path = ...
        fileparts(date_path);
end


% =====================================================================
% Helpers matrices de chemins
% =====================================================================

function out = subset_rows_safe_4col(C, idx)

    if isempty(C)

        out = ...
            cell(numel(idx),4);

        return;
    end

    C = ...
        force_4col(C);

    out = ...
        C(idx,:);
end


function out = subset_rows_safe_1col(C, idx)

    if isempty(C)

        out = ...
            cell(numel(idx),1);

        return;
    end

    C = ...
        C(:);

    out = ...
        cell(numel(idx),1);

    valid_idx = ...
        idx <= numel(C);

    out(valid_idx,1) = ...
        C(idx(valid_idx),1);
end


function out = subset_rows_safe_5col(C, idx)

    if isempty(C)

        out = ...
            cell(numel(idx),5);

        return;
    end

    C = ...
        force_5col(C);

    out = ...
        C(idx,:);
end


function out = first_col_safe(C)

    if isempty(C)

        out = {};
        return;
    end

    C = ...
        force_4col(C);

    out = ...
        C(:,1);
end


function C4 = force_4col(C)

    if isempty(C)

        C4 = ...
            cell(0,4);

        return;
    end

    nRows = ...
        size(C,1);

    nCols = ...
        size(C,2);

    C4 = ...
        cell(nRows,4);

    C4(:,1:min(4,nCols)) = ...
        C(:,1:min(4,nCols));
end


function C5 = force_5col(C)

    if isempty(C)

        C5 = ...
            cell(0,5);

        return;
    end

    nRows = ...
        size(C,1);

    nCols = ...
        size(C,2);

    C5 = ...
        cell(nRows,5);

    C5(:,1:min(5,nCols)) = ...
        C(:,1:min(5,nCols));
end


function out = concat_cell_matrices_4col(a, b)

    a = ...
        force_4col(a);

    b = ...
        force_4col(b);

    if isempty(a)

        out = ...
            b;

    elseif isempty(b)

        out = ...
            a;

    else

        out = ...
            [a; b];
    end
end


function out = concat_cell_matrices_5col(a, b)

    a = ...
        force_5col(a);

    b = ...
        force_5col(b);

    if isempty(a)

        out = ...
            b;

    elseif isempty(b)

        out = ...
            a;

    else

        out = ...
            [a; b];
    end
end


% =====================================================================
% Groupement par type
% =====================================================================

function selected_groups_by_type = group_selected_groups_by_type( ...
        selected_groups_flat)

    selected_groups_by_type = ...
        struct();

    if isempty(selected_groups_flat)
        return;
    end

    animal_types = ...
        unique( ...
            string({selected_groups_flat.type}), ...
            'stable');

    for i = 1:numel(animal_types)

        current_type = ...
            char(animal_types(i));

        if isempty(current_type)
            continue;
        end

        idx = ...
            strcmpi( ...
                {selected_groups_flat.type}, ...
                current_type);

        selected_groups_by_type.( ...
            matlab.lang.makeValidName(current_type)) = ...
                selected_groups_flat(idx);
    end
end


% =====================================================================
% Suite2p optionnel
% =====================================================================

function tf = has_any_suite2p_in_selected_groups(selected_groups)

    tf = false;

    if isempty(selected_groups) || ...
            ~isstruct(selected_groups) || ...
            isempty(fieldnames(selected_groups))

        return;
    end

    type_names = ...
        fieldnames(selected_groups);

    for t = 1:numel(type_names)

        current_type = ...
            type_names{t};

        for k = 1:numel(selected_groups.(current_type))

            group = ...
                selected_groups.(current_type)(k);

            if ~isfield(group, 'paths') || ...
                    ~isstruct(group.paths) || ...
                    ~isfield(group.paths, 'suite2p') || ...
                    isempty(group.paths.suite2p)

                continue;
            end

            suite2p_group = ...
                group.paths.suite2p;

            if ~iscell(suite2p_group)
                continue;
            end

            for r = 1:size(suite2p_group,1)

                for c = 1:size(suite2p_group,2)

                    value = ...
                        suite2p_group{r,c};

                    while iscell(value)

                        if isempty(value)

                            value = [];
                            break;
                        end

                        value = ...
                            value{1};
                    end

                    if ~isempty(value)

                        tf = true;
                        return;
                    end
                end
            end
        end
    end
end


function selected_groups = initialize_empty_gcamp_paths(selected_groups)

    if isempty(selected_groups) || ...
            ~isstruct(selected_groups)

        return;
    end

    type_names = ...
        fieldnames(selected_groups);

    for t = 1:numel(type_names)

        current_type = ...
            type_names{t};

        for k = 1:numel(selected_groups.(current_type))

            group = ...
                selected_groups.(current_type)(k);

            nRecordings = ...
                get_recording_count(group);

            if ~isfield(selected_groups.(current_type)(k), 'paths') || ...
                    ~isstruct(selected_groups.(current_type)(k).paths)

                selected_groups.(current_type)(k).paths = ...
                    struct();
            end

            selected_groups.(current_type)(k).paths.gcamp_root = ...
                cell(nRecordings,1);

            selected_groups.(current_type)(k).paths.gcamp_output = ...
                cell(nRecordings,1);
        end
    end
end
