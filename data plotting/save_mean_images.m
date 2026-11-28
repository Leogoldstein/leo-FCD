function [meanImgs, meanImgsE] = save_mean_images( ...
    label, ...
    current_animal, ...
    current_ages, ...
    current_dates, ...
    numAcquisitions, ...
    gcamp_output_folders, ...
    current_gcamp_folders)
%SAVE_MEAN_IMAGES Save Suite2p raw and enhanced mean images.
%
%  meanImgs{m}{p}  : raw mean image (meanImg)
%  meanImgsE{m}{p} : enhanced image (meanImgE, 16-bit display scale)
%
%  m = recording index, p = plane index.
%
%  Compatible with previous calls:
%      meanImgs = save_mean_images(...);
%  Optional second output:
%      [meanImgs, meanImgsE] = save_mean_images(...);
%
%  For each plane, creates independently (if missing):
%      Mean_image_<label>_of_<animal>_<date>_<age>_planeN.tif
%      Mean_image_enhanced_<label>_of_<animal>_<date>_<age>_planeN.tif
%
%  meanImgE is taken from Suite2p ops.npy (fallback ops.mat).
%  It is NOT recomputed with CLAHE if absent.
%  Existing TIFFs are reused; other missing TIFFs are still generated.
%  meanImgE is normalized to uint16 for visualisation in TIFF.
%
%  Copy each existing/created mean-image TIFF to:
%      E:\img\Mean_images\<current_animal>\Green  for GCaMP
%      E:\img\Mean_images\<current_animal>\Red    for electroporated
%  Copies are byte-for-byte identical; original TIFFs are left in place.
%  If the E: drive is missing, all mirror copying is skipped.

    meanImgs  = cell(1, numAcquisitions);
    meanImgsE = cell(1, numAcquisitions);

    label_clean  = strrep(char(string(label)), ' ', '_');
    animal_clean = strrep(char(string(current_animal)), ' ', '_');

    % Additional, centralised copy of mean-image TIFFs (including cached files).
    % Channel names are interpreted without case sensitivity.
    label_lower = lower(strtrim(char(string(label))));
    if contains(label_lower, 'gcamp') || strcmp(label_lower, 'green')
        mirror_channel = 'Green';
    elseif contains(label_lower, 'electropor') || ...
            contains(label_lower, 'électropor') || ...
            strcmp(label_lower, 'red')
        mirror_channel = 'Red';
    else
        mirror_channel = '';
        warning('save_mean_images:UnknownChannel', ...
            'Cannot determine Green/Red directory for label "%s". Mirrors skipped.', ...
            char(string(label)));
    end

    % Check the drive before trying to create any mirror directories.
    % If E: is unavailable (e.g., external drive disconnected), skip
    % mirroring altogether without affecting the normal image processing.
    if isempty(mirror_channel)
        mirror_folder = '';
    elseif ~isfolder('E:\')
        mirror_folder = '';
        fprintf('    Mirror skipped: drive E: is not available.\n');
    else
        mirror_folder = fullfile( ...
            'E:\img\Mean_images', ...
            char(string(current_animal)), mirror_channel);
    end

    fprintf('\n============================================================\n');
    fprintf('MEAN IMAGE PROCESSING (meanImg + meanImgE)\n');
    fprintf('Animal    : %s\n', char(string(current_animal)));
    fprintf('Channel   : %s\n', char(string(label)));
    fprintf('Recordings: %d\n', numAcquisitions);

    for m = 1:numAcquisitions
        fall_paths = current_gcamp_folders{m};
        if isempty(fall_paths)
            fall_paths = {};
        elseif ischar(fall_paths) || isstring(fall_paths)
            fall_paths = {char(fall_paths)};
        end

        nPlanes = numel(fall_paths);
        meanImgs{m}  = cell(nPlanes, 1);
        meanImgsE{m} = cell(nPlanes, 1);

        age_name  = get_age_name(current_ages, m);
        date_name = get_date_name(current_dates, m);
        age_clean = strrep(age_name, ' ', '_');
        date_clean = strrep(date_name, ' ', '_');
        date_clean = strrep(date_clean, '/', '-');
        date_clean = strrep(date_clean, '\', '-');
        date_clean = strrep(date_clean, ':', '-');

        fprintf('\n------------------------------------------------------------\n');
        fprintf('Recording %d/%d | %s | %s | planes: %d\n', ...
            m, numAcquisitions, date_name, age_name, nPlanes);
        fprintf('------------------------------------------------------------\n');

        valid_raw      = false(nPlanes, 1);
        valid_enhanced = false(nPlanes, 1);

        for p = 1:nPlanes
            fprintf('\n  Plane %d/%d\n', p, nPlanes);
            output_folder_plane = get_output_plane_folder( ...
                gcamp_output_folders, m, p);

            if isempty(output_folder_plane)
                warning('save_mean_images:MissingOutputFolder', ...
                    'Recording %d | plane %d: missing output folder.', m, p);
                continue;
            end

            tif_raw = fullfile(output_folder_plane, sprintf( ...
                'Mean_image_%s_of_%s_%s_%s_plane%d.tif', ...
                label_clean, animal_clean, date_clean, age_clean, p-1));

            tif_enhanced = fullfile(output_folder_plane, sprintf( ...
                'Mean_image_enhanced_%s_of_%s_%s_%s_plane%d.tif', ...
                label_clean, animal_clean, date_clean, age_clean, p-1));

            % Read existing images *independently*. An existing raw TIFF
            % must not prevent generation of an enhanced TIFF, or vice versa.
            if isfile(tif_raw)
                try
                    meanImgs{m}{p} = double(imread(tif_raw));
                    valid_raw(p) = true;
                    fprintf('    Raw: existing TIFF loaded.\n');
                    copy_mean_image_to_mirror(tif_raw, mirror_folder);
                catch ME
                    warning('save_mean_images:RawTiffReadFailed', ...
                        'Unable to load %s: %s', tif_raw, ME.message);
                end
            end

            if isfile(tif_enhanced)
                try
                    meanImgsE{m}{p} = double(imread(tif_enhanced));
                    valid_enhanced(p) = true;
                    fprintf('    Enhanced: existing TIFF loaded.\n');
                    copy_mean_image_to_mirror(tif_enhanced, mirror_folder);
                catch ME
                    warning('save_mean_images:EnhancedTiffReadFailed', ...
                        'Unable to load %s: %s', tif_enhanced, ME.message);
                end
            end

            need_raw = ~valid_raw(p);
            need_enhanced = ~valid_enhanced(p);
            if ~need_raw && ~need_enhanced
                continue;
            end

            fall_path = fall_paths{p};
            if isempty(fall_path)
                warning('save_mean_images:EmptySuite2pPath', ...
                    'Recording %d | plane %d: Suite2p path is empty.', m, p);
                continue;
            end

            fall_path = char(string(fall_path));
            if isfolder(fall_path)
                plane_dir = fall_path;
            elseif isfile(fall_path)
                plane_dir = fileparts(fall_path);
            else
                warning('save_mean_images:InvalidSuite2pPath', ...
                    'Recording %d | plane %d: invalid Suite2p path: %s', ...
                    m, p, fall_path);
                continue;
            end

            fprintf('    Suite2p: %s\n', plane_dir);
            ops_npy = fullfile(plane_dir, 'ops.npy');
            ops_mat = fullfile(plane_dir, 'ops.mat');

            raw_data = [];
            enhanced_data = [];

            % Prefer ops.npy. Each field is loaded separately: if meanImgE
            % is absent, that must not prevent loading and saving meanImg.
            if isfile(ops_npy)
                try
                    mod = py.importlib.import_module('python_function');
                    ops = mod.read_npy_file(ops_npy);
                    if need_raw
                        try
                            raw_data = double(ops{'meanImg'});
                        catch ME
                            fprintf('    ops.npy meanImg unavailable: %s\n', ME.message);
                        end
                    end
                    if need_enhanced
                        try
                            enhanced_data = double(ops{'meanImgE'});
                        catch ME
                            fprintf('    ops.npy meanImgE unavailable: %s\n', ME.message);
                        end
                    end
                catch ME
                    warning('save_mean_images:OpsNpyReadFailed', ...
                        'Cannot read %s: %s', ops_npy, ME.message);
                end
            end

            % Use ops.mat only for fields still missing.
            missing_raw = need_raw && isempty(raw_data);
            missing_enhanced = need_enhanced && isempty(enhanced_data);
            if (missing_raw || missing_enhanced) && isfile(ops_mat)
                try
                    data_ops = load(ops_mat, 'ops');
                    if isfield(data_ops, 'ops')
                        ops = data_ops.ops;
                        if missing_raw && isfield(ops, 'meanImg')
                            raw_data = double(ops.meanImg);
                        end
                        if missing_enhanced && isfield(ops, 'meanImgE')
                            enhanced_data = double(ops.meanImgE);
                        end
                    end
                catch ME
                    warning('save_mean_images:OpsMatReadFailed', ...
                        'Cannot read %s: %s', ops_mat, ME.message);
                end
            end

            if need_raw
                if isempty(raw_data)
                    warning('save_mean_images:MissingMeanImg', ...
                        'Recording %d | plane %d: meanImg unavailable.', m, p);
                else
                    meanImgs{m}{p} = raw_data;
                    valid_raw(p) = true;
                    try
                        imwrite(raw_to_uint16(raw_data), tif_raw);
                        fprintf('    Raw: TIFF saved: %s\n', tif_raw);
                        copy_mean_image_to_mirror(tif_raw, mirror_folder);
                    catch ME
                        warning('save_mean_images:RawTiffWriteFailed', ...
                            'Cannot save %s: %s', tif_raw, ME.message);
                    end
                end
            end

            if need_enhanced
                if isempty(enhanced_data)
                    warning('save_mean_images:MissingMeanImgE', ...
                        ['Recording %d | plane %d: Suite2p meanImgE absent; ' ...
                         'enhanced TIFF not generated.'], m, p);
                else
                    % Each enhanced TIFF uses the same 16-bit conversion
                    % as its returned in-memory data. TIFF is for display.
                    enhanced_uint16 = enhanced_to_uint16(enhanced_data);
                    meanImgsE{m}{p} = double(enhanced_uint16);
                    valid_enhanced(p) = true;
                    try
                        imwrite(enhanced_uint16, tif_enhanced);
                        fprintf('    Enhanced: TIFF saved: %s\n', tif_enhanced);
                        copy_mean_image_to_mirror(tif_enhanced, mirror_folder);
                    catch ME
                        warning('save_mean_images:EnhancedTiffWriteFailed', ...
                            'Cannot save %s: %s', tif_enhanced, ME.message);
                    end
                end
            end
        end

    end

    fprintf('\n============================================================\n');
    fprintf('MEAN IMAGE PROCESSING COMPLETED\n');
    fprintf('Animal : %s\n', char(string(current_animal)));
    fprintf('Channel: %s\n', char(string(label)));
    fprintf('============================================================\n');
end


% =====================================================================
% Additional helpers for TIFF saving and mirroring
% =====================================================================
function copy_mean_image_to_mirror(source_filename, mirror_folder)
    % Preserve the original location and TIFF bytes; mirror by filename.
    if isempty(mirror_folder) || ~isfile(source_filename) || ...
            ~isfolder('E:\')
        return;
    end

    try
        if ~isfolder(mirror_folder)
            [ok, msg] = mkdir(mirror_folder);
            if ~ok
                error('Cannot create folder %s: %s', mirror_folder, msg);
            end
        end

        destination = fullfile(mirror_folder, ...
            string_filename(source_filename));
        [ok, msg] = copyfile(source_filename, destination, 'f');
        if ~ok
            error('copyfile failed: %s', msg);
        end
        fprintf('    Mirror: %s\n', destination);
    catch ME
        warning('save_mean_images:MirrorCopyFailed', ...
            'Cannot copy %s to %s: %s', ...
            source_filename, mirror_folder, ME.message);
    end
end

function filename = string_filename(pathstr)
    [~, basename, ext] = fileparts(pathstr);
    filename = [basename ext];
end

function result = raw_to_uint16(img)
    img = double(img);
    img(~isfinite(img)) = 0;
    result = uint16(max(min(img, 65535), 0));
end

function result = enhanced_to_uint16(img)
    % MeanImgE can be stored on a very narrow intensity range. Convert to
    % 16-bit display intensities; do not truncate e.g. a 0..1 meanImgE.
    img = double(img);
    valid = isfinite(img);
    if ~any(valid(:))
        result = zeros(size(img), 'uint16');
        return;
    end

    limits = prctile(img(valid), [0.5, 99.5]);
    lower_bound = limits(1);
    upper_bound = limits(2);
    if upper_bound <= lower_bound
        lower_bound = min(img(valid));
        upper_bound = max(img(valid));
    end
    if upper_bound <= lower_bound
        result = zeros(size(img), 'uint16');
        return;
    end

    img(~valid) = lower_bound;
    img = (img - lower_bound) / (upper_bound - lower_bound);
    result = uint16(65535 * max(min(img, 1), 0));
end

% =====================================================================
% Helpers
% =====================================================================

function age_name = get_age_name(current_ages, m)

    age_name = 'age_unknown';

    if isempty(current_ages) || ...
            m > numel(current_ages)

        return;

    end

    current_age = current_ages{m};

    if isempty(current_age)

        return;

    end

    age_name = char(string(current_age));

end


% =====================================================================
function date_name = get_date_name(current_dates, m)

    date_name = 'date_unknown';

    if isempty(current_dates) || ...
            m > numel(current_dates)

        return;

    end

    current_date = current_dates{m};

    if isempty(current_date)

        return;

    end

    date_name = char(string(current_date));

end


% =====================================================================
function output_folder_plane = get_output_plane_folder( ...
    gcamp_output_folders, ...
    m, ...
    p)

    output_folder_plane = '';

    if isempty(gcamp_output_folders) || ...
            m > numel(gcamp_output_folders) || ...
            isempty(gcamp_output_folders{m})

        return;

    end

    folders_m = gcamp_output_folders{m};

    if ischar(folders_m) || isstring(folders_m)

        if p == 1

            output_folder_plane = char(folders_m);

        end

        return;

    end

    if ~iscell(folders_m) || ...
            p > numel(folders_m) || ...
            isempty(folders_m{p})

        return;

    end

    output_folder_plane = char( ...
        string(folders_m{p}));

end
