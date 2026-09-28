function [selected_groups, recap_filtered] = filter_selected_groups_by_recording_keep(selected_groups, recap_all)
%FILTER_SELECTED_GROUPS_BY_RECORDING_KEEP Ne garder que les recordings acceptes.
% [selected_groups, recap_filtered] = ...
%     filter_selected_groups_by_recording_keep(selected_groups, recap_all)
%
% La decision est prise PAR PLAN :
%   1   = accepte
%   0   = refuse
%   NaN = non decide dans recap_all.(type)
%   []  = non decide dans data.recording_keep_group{m}{p}
%
% Une decision absente ou invalide declenche un warning non bloquant.
% Elle est traitee comme non acceptee, sans etre convertie en 0.
% Un recording reste selectionne si AU MOINS UN plan est accepte.
% Un animal sans recording accepte est retire.
%
% Nouveau format recap_all obligatoire si recap_all est fourni :
%   recap_all.FCD
%   recap_all.SHAM
%   recap_all.WT
%   ...
%
% Chaque table contient au minimum :
%   Line | Animal | Date | TSeries | Plane | recording_keep
%
% Une ligne = un plan. Plane utilise l'index physique 0,1,2,...
% Les colonnes Line / Animal / Date / TSeries peuvent etre vides sur les
% lignes suivantes du meme recording. Elles sont remplies logiquement
% uniquement pour la correspondance, sans modifier recap_all.
%
% Aucun ancien format avec cell(nPlanes,1) dans recording_keep n'est migre.
%
% Si recap_all n'est pas fourni, les statuts viennent de :
%   data.recording_keep_group{m}{p}
%
% Les recordings ecartes sont retires de dates, ages, paths, metadata et
% data (en conservant les colonnes de chemins et les indices des plans).
% Les plans refuses/non decides d'un recording partiellement accepte ne
% sont PAS effaces : utiliser data.recording_keep_mask_group{m}(p) pour les
% ignorer dans les calculs par plan, sans decaler leurs indices physiques.
%
% recap_filtered conserve toutes les lignes de plans des recordings gardes.
% Aucun fichier sur disque n'est modifie.
    if nargin < 1 || isempty(selected_groups)
        if nargin < 2
            recap_filtered = [];
        else
            recap_filtered = recap_all;
        end
        return;
    end
    use_recap = nargin >= 2 && ~isempty(recap_all);
    if use_recap
        if ~isstruct(recap_all) || ~isscalar(recap_all)
            error('filter_recordings:InvalidRecap', ...
                'recap_all doit etre une structure scalaire organisee par type.');
        end
        recap_filtered = struct();
    else
        recap_filtered = [];
    end
    type_names = fieldnames(selected_groups);
    for t = 1:numel(type_names)
        type_name = type_names{t};
        animals = selected_groups.(type_name);
        filtered_animals = animals([]);
        if use_recap
            if ~isfield(recap_all,type_name)
                error('filter_recordings:MissingRecapType', ...
                    'recap_all.%s est absent.',type_name);
            end
            recap_type = recap_all.(type_name);
            validate_recap_type_table(recap_type,type_name);
            recap_rows_kept_type = false(height(recap_type),1);
            [recap_lines,recap_animals,recap_dates,recap_tseries] = ...
                expanded_recap_identity(recap_type);
        end
        for k = 1:numel(animals)
            group = animals(k);
            nRec = recording_count(group);
            if nRec == 0
                continue;
            end
            if ~isfield(group,'data') || ~isstruct(group.data)
                group.data = struct();
            end
            keep_recordings = false(nRec,1);
            plane_masks = cell(nRec,1);
            statuses = cell(nRec,1);
            for m = 1:nRec
                if use_recap
                    if ~isfield(group,'line') || isempty(group.line) || ...
                            ~isfield(group,'animal') || isempty(group.animal) || ...
                            ~isfield(group,'dates') || numel(group.dates) < m || ...
                            ~isfield(group,'paths') || ~isstruct(group.paths) || ...
                            ~isfield(group.paths,'TSeries') || ...
                            size(group.paths.TSeries,1) < m || ...
                            size(group.paths.TSeries,2) < 1 || ...
                            isempty(group.paths.TSeries{m,1})
                        error('filter_recordings:MissingIdentity', ...
                            'Identite incomplete : %s / animal %d / recording %d.', ...
                            type_name,k,m);
                    end
                    current_line = strtrim(string(group.line));
                    current_animal = strtrim(string(group.animal));
                    current_date = normalize_date(record_item(group.dates,m));
                    current_tseries = tseries_name(group.paths.TSeries{m,1});
                    match = strcmpi(recap_lines,current_line) & ...
                        strcmpi(recap_animals,current_animal) & ...
                        strcmpi(recap_dates,current_date) & ...
                        strcmpi(recap_tseries,current_tseries);
                    idx = find(match);
                    if isempty(idx)
                        error('filter_recordings:RecapMatch', ...
                            ['Correspondance recap absente : %s / %s / %s / %s / %s.'], ...
                            type_name,current_line,current_animal,current_date,current_tseries);
                    end
                    raw = recap_statuses_by_plane(recap_type,idx,type_name,group,m);
                else
                    idx = [];
                    if isfield(group.data,'recording_keep_group') && ...
                            iscell(group.data.recording_keep_group) && ...
                            numel(group.data.recording_keep_group) >= m
                        raw = group.data.recording_keep_group{m};
                    else
                        raw = [];
                    end
                end
                warn_missing_decisions(raw,type_name,group,m);
                statuses{m} = raw;
                plane_masks{m} = accepted_planes(raw);
                keep_recordings(m) = any(plane_masks{m});
                if use_recap && keep_recordings(m)
                    recap_rows_kept_type(idx) = true;
                end
            end
            keep_idx = find(keep_recordings);
            fprintf('%s / %s : %d recording(s) conserve(s) sur %d.\n', ...
                type_name,char(string(group.animal)),numel(keep_idx),nRec);
            if isempty(keep_idx)
                continue;
            end
            group = subset_recording_fields(group,keep_idx,nRec);
            group.data.recording_keep_mask_group = plane_masks(keep_idx);
            if use_recap
                group.data.recording_keep_group = statuses(keep_idx);
            end
            filtered_animals(end+1) = group; %#ok<AGROW>
        end
        selected_groups.(type_name) = filtered_animals;
        if use_recap
            recap_filtered.(type_name) = recap_type(recap_rows_kept_type,:);
        end
    end
end
function validate_recap_type_table(recap_type,type_name)
    if ~istable(recap_type)
        error('filter_recordings:InvalidRecapType', ...
            'recap_all.%s doit etre une table.',type_name);
    end
    required = {'Line','Animal','Date','TSeries','Plane','recording_keep'};
    if ~all(ismember(required,recap_type.Properties.VariableNames))
        error('filter_recordings:InvalidRecapType', ...
            ['recap_all.%s doit contenir les colonnes Line, Animal, Date, ' ...
             'TSeries, Plane et recording_keep.'],type_name);
    end
    if iscell(recap_type.Plane) || iscell(recap_type.recording_keep)
        error('filter_recordings:LegacyRecapUnsupported', ...
            ['recap_all.%s utilise un ancien format cellulaire. ' ...
             'Le format attendu est une ligne par plan avec Plane et ' ...
             'recording_keep scalaires.'],type_name);
    end
    if ~(isnumeric(recap_type.Plane) || islogical(recap_type.Plane))
        error('filter_recordings:InvalidPlaneColumn', ...
            'recap_all.%s.Plane doit etre numerique.',type_name);
    end
    if ~(isnumeric(recap_type.recording_keep) || islogical(recap_type.recording_keep))
        error('filter_recordings:InvalidKeepColumn', ...
            'recap_all.%s.recording_keep doit etre numerique/logique.',type_name);
    end
end
function [lines_out,animals_out,dates_out,tseries_out] = expanded_recap_identity(recap_type)
    lines_out = fill_down_strings(recap_type.Line);
    animals_out = fill_down_strings(recap_type.Animal);
    dates_raw = fill_down_values_as_strings(recap_type.Date);
    tseries_raw = fill_down_values_as_strings(recap_type.TSeries);
    dates_out = strings(height(recap_type),1);
    tseries_out = strings(height(recap_type),1);
    for r = 1:height(recap_type)
        dates_out(r) = normalize_date(dates_raw(r));
        tseries_out(r) = tseries_name(tseries_raw(r));
    end
end
function values = fill_down_strings(values)
    values = string(values(:));
    values = strtrim(values);
    for r = 2:numel(values)
        if ismissing(values(r)) || values(r) == ""
            values(r) = values(r-1);
        end
    end
end
function values = fill_down_values_as_strings(values)
    if iscell(values)
        out = strings(numel(values),1);
        for r = 1:numel(values)
            current = values{r};
            while iscell(current)
                if isempty(current)
                    current = "";
                    break;
                end
                current = current{1};
            end
            if isempty(current)
                out(r) = "";
            elseif isdatetime(current)
                out(r) = string(current,'dd-MM-yyyy');
            else
                tmp = string(current);
                if isempty(tmp) || ismissing(tmp(1))
                    out(r) = "";
                else
                    out(r) = strtrim(tmp(1));
                end
            end
        end
        values = out;
    else
        values = string(values(:));
        values = strtrim(values);
    end
    for r = 2:numel(values)
        if ismissing(values(r)) || values(r) == ""
            values(r) = values(r-1);
        end
    end
end
function raw = recap_statuses_by_plane(recap_type,idx,type_name,group,m)
    plane_values = double(recap_type.Plane(idx));
    if any(~isfinite(plane_values)) || any(plane_values < 0) || ...
            any(abs(plane_values-round(plane_values)) > 0)
        error('filter_recordings:InvalidPlaneIndex', ...
            'Plane invalide dans recap_all.%s pour %s / recording %d.', ...
            type_name,char(string(group.animal)),m);
    end
    plane_values = round(plane_values(:));
    if numel(unique(plane_values)) ~= numel(plane_values)
        error('filter_recordings:DuplicatePlane', ...
            ['Plusieurs lignes du recap correspondent au meme plan : ' ...
             '%s / %s / recording %d.'], ...
            type_name,char(string(group.animal)),m);
    end
    nPlanes = max(plane_values) + 1;
    raw = cell(nPlanes,1);
    keep_values = double(recap_type.recording_keep(idx));
    keep_values = keep_values(:);
    for q = 1:numel(idx)
        p = plane_values(q) + 1;
        value = keep_values(q);
        if isfinite(value) && ismember(value,[0 1])
            raw{p} = value;
        else
            raw{p} = [];
        end
    end
end
function warn_missing_decisions(raw,type_name,group,m)
    record_label = sprintf('%s / %s / recording %d', ...
        char(string(type_name)),char(string(group.animal)),m);
    if isfield(group,'dates') && numel(group.dates) >= m
        record_label = sprintf('%s / %s',record_label, ...
            char(normalize_date(record_item(group.dates,m))));
    end
    if isfield(group,'paths') && isstruct(group.paths) && ...
            isfield(group.paths,'TSeries') && ...
            size(group.paths.TSeries,1) >= m && ...
            size(group.paths.TSeries,2) >= 1
        record_label = sprintf('%s / %s',record_label, ...
            char(tseries_name(group.paths.TSeries{m,1})));
    end
    if iscell(raw)
        if isempty(raw)
            warning('filter_recordings:DecisionMissing', ...
                ['Decision recording_keep absente : %s. ' ...
                 'Recording non retenu sauf autre plan accepte.'],record_label);
            return;
        end
        for p = 1:numel(raw)
            if ~is_valid_decision(raw{p})
                warning('filter_recordings:DecisionMissing', ...
                    ['Decision recording_keep absente ou invalide : ' ...
                     '%s / plan %d. Plan non retenu.'],record_label,p-1);
            end
        end
    elseif (isnumeric(raw) || islogical(raw)) && isvector(raw) && numel(raw) > 1
        for p = 1:numel(raw)
            if ~is_valid_decision(raw(p))
                warning('filter_recordings:DecisionMissing', ...
                    ['Decision recording_keep absente ou invalide : ' ...
                     '%s / plan %d. Plan non retenu.'],record_label,p-1);
            end
        end
    elseif ~is_valid_decision(raw)
        warning('filter_recordings:DecisionMissing', ...
            ['Decision recording_keep absente ou invalide : %s. ' ...
             'Recording non retenu sauf autre plan accepte.'],record_label);
    end
end
function tf = is_valid_decision(value)
    tf = (isnumeric(value) || islogical(value)) && ...
        isscalar(value) && isreal(value) && ...
        isfinite(double(value)) && ismember(double(value),[0 1]);
end
function n = recording_count(group)
    n = 0;
    if isfield(group,'paths') && isstruct(group.paths) && ...
            isfield(group.paths,'TSeries') && ~isempty(group.paths.TSeries)
        n = size(group.paths.TSeries,1);
    elseif isfield(group,'dates') && ~isempty(group.dates)
        n = numel(group.dates);
    elseif isfield(group,'data') && isstruct(group.data) && ...
            isfield(group.data,'recording_keep_group')
        n = numel(group.data.recording_keep_group);
    end
end
function mask = accepted_planes(raw)
    if iscell(raw)
        mask = false(numel(raw),1);
        for p = 1:numel(raw)
            mask(p) = is_accepted(raw{p});
        end
    elseif (isnumeric(raw) || islogical(raw)) && isvector(raw) && numel(raw) > 1
        mask = false(numel(raw),1);
        for p = 1:numel(raw)
            mask(p) = is_accepted(raw(p));
        end
    else
        mask = is_accepted(raw);
    end
end
function tf = is_accepted(value)
    tf = (isnumeric(value) || islogical(value)) && ...
        isscalar(value) && isreal(value) && ...
        isfinite(double(value)) && double(value) == 1;
end
function out = subset_recording_fields(value,idx,nRec)
    if isstruct(value)
        if isscalar(value)
            out = value;
            fn = fieldnames(value);
            for f = 1:numel(fn)
                out.(fn{f}) = subset_recording_fields(value.(fn{f}),idx,nRec);
            end
        elseif numel(value) == nRec
            out = value(idx);
        else
            out = value;
        end
    elseif iscell(value)
        if size(value,1) == nRec
            out = value(idx,:);
        elseif isvector(value) && numel(value) == nRec
            out = value(idx);
        else
            out = value;
        end
    elseif (isnumeric(value) || islogical(value) || isstring(value)) && ...
            isvector(value) && numel(value) == nRec && nRec > 1
        out = value(idx);
    elseif istable(value) && height(value) == nRec
        out = value(idx,:);
    else
        out = value;
    end
end
function value = record_item(items,m)
    if iscell(items)
        value = items{m};
    else
        value = items(m);
    end
end
function date_text = normalize_date(value)
    while iscell(value)
        if isempty(value)
            date_text = "";
            return;
        end
        value = value{1};
    end
    if isdatetime(value)
        date_text = string(value,'dd-MM-yyyy');
    else
        date_text = string(value);
    end
    if isempty(date_text) || ismissing(date_text(1))
        date_text = "";
    else
        date_text = strtrim(date_text(1));
    end
end
function name = tseries_name(value)
    while iscell(value)
        if isempty(value)
            name = "";
            return;
        end
        value = value{1};
    end
    if isempty(value)
        name = "";
        return;
    end
    path = regexprep(char(string(value)),'[\\/]+$','');
    chunks = regexp(path,'[\\/]','split');
    name = string(chunks{end});
end
