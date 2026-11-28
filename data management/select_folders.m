function [ ...
        selectedFolders, ...
        automatic_selection, ...
        selection_mode, ...
        age_group, ...
        treatment_status ...
    ] = ...
    select_folders( ...
        initial_folder, ...
        include_electroporated_cells)

    %==============================================================%
    % Vérifications
    %==============================================================%
    if ~isfolder(initial_folder)

        error( ...
            'The initial folder does not exist.');
    end


    if nargin < 2 || ...
            isempty(include_electroporated_cells)

        include_electroporated_cells = ...
            0;
    end


    if ~ismember( ...
            include_electroporated_cells, ...
            [0 1])

        error( ...
            'include_electroporated_cells must be 0 or 1.');
    end


    [~, lastFolderName] = ...
        fileparts(initial_folder);


    %==============================================================%
    % Outputs par défaut
    %==============================================================%
    selectedFolders = ...
        {};


    automatic_selection = ...
        false;


    selection_mode = ...
        '';


    age_group = ...
        '';

    % Traitement applicable uniquement au groupe FCD Adult.
    treatment_status = ...
        'non-treated';


    %==============================================================%
    % Folder selection mode
    %==============================================================%
    choice = ...
        questdlg( ...
            'Do you want to select specific folders or all folders?', ...
            'Folder Selection Mode', ...
            'Specific Folders', ...
            'Pre-selected folders', ...
            'Cancel', ...
            'Pre-selected folders');


    %==============================================================%
    % Réponse utilisateur
    %==============================================================%
    switch choice

        %==========================================================%
        % MANUAL SELECTION
        %==========================================================%
        case 'Specific Folders'
    
        automatic_selection = ...
            false;
    
        selection_mode = ...
            'manual';
    
    
        %======================================================%
        % Groupe d'âge nécessaire pour FCD / SHAM
        %======================================================%
        if ismember( ...
                upper(lastFolderName), ...
                {'FCD', 'SHAM'})
    
            age_group = ...
                questdlg( ...
                    sprintf( ...
                        'Select age group for %s:', ...
                        upper(lastFolderName)), ...
                    'Age Group', ...
                    'Development', ...
                    'Adult', ...
                    'Cancel', ...
                    'Adult');
    
    
            if isempty(age_group) || ...
                    strcmp(age_group, 'Cancel')
    
                automatic_selection = ...
                    false;
    
                selection_mode = ...
                    '';
    
                age_group = ...
                    '';
    
                selectedFolders = ...
                    {};
    
                fprintf( ...
                    '[SELECT] Age group selection canceled.\n');
    
                return;
            end
    
        else
    
            age_group = ...
                '';
        end


            % Pour FCD Adult uniquement : choix du traitement.
            if strcmpi(lastFolderName, 'FCD') && ...
                    strcmpi(age_group, 'Adult')

                treatment_status = select_treatment_status();

                if isempty(treatment_status)
                    selectedFolders = {};
                    selection_mode = '';
                    age_group = '';
                    return;
                end
            end

            % Pour la sélection spécifique FCD Adult, ne conserver que
            % "before" (non traités) ou "after" (traités) dans chaque date.
            % Pour les autres groupes, conserver le comportement historique.
            desired_subfolder = '';
            if strcmpi(lastFolderName, 'FCD') && ...
                    strcmpi(age_group, 'Adult')
                if strcmpi(treatment_status, 'non-treated')
                    desired_subfolder = 'before';
                elseif strcmpi(treatment_status, 'treated')
                    desired_subfolder = 'after';
                end
            end

            while true

                selectedFolder = ...
                    uigetdir( ...
                        initial_folder, ...
                        'Select a folder');


                if isequal( ...
                        selectedFolder, ...
                        0)

                    disp( ...
                        'User clicked Cancel. Exiting folder selection.');

                    break;
                end


                selectedFolders = [ ...
                    selectedFolders, ...
                    process_folder( ...
                        selectedFolder, desired_subfolder)]; %#ok<AGROW>


                anotherChoice = ...
                    questdlg( ...
                        'Select another folder?', ...
                        'Folder Selection', ...
                        'Yes', ...
                        'No', ...
                        'No');


                if ~strcmp( ...
                        anotherChoice, ...
                        'Yes')

                    break;
                end
            end


        %==========================================================%
        % PRE-SELECTED FOLDERS
        %==========================================================%
        case 'Pre-selected folders'

            automatic_selection = ...
                true;


            selection_mode = ...
                'preselected';


            %======================================================%
            % FCD / SHAM
            %
            % First subdivision:
            %   Development
            %   Adult
            %
            % Then:
            %   non-electroporated
            %   electroporated
            %======================================================%
            if ismember( ...
                    upper(lastFolderName), ...
                    {'FCD', 'SHAM'})

                %--------------------------------------------------%
                % Select Development / Adult
                %--------------------------------------------------%
                age_group = questdlg( ...
                    sprintf( ...
                        'Select pre-selected group for %s:', ...
                        upper(lastFolderName)), ...
                    'Pre-selected Group', ...
                    'Development', ...
                    'Adult', ...
                    'Cancel', ...
                    'Adult');


                %--------------------------------------------------%
                % Cancel
                %--------------------------------------------------%
                if isempty(age_group) || ...
                        strcmp(age_group, 'Cancel')

                    automatic_selection = ...
                        false;


                    selection_mode = ...
                        '';


                    age_group = ...
                        '';


                    selectedFolders = ...
                        {};


                    fprintf( ...
                        '[SELECT] Pre-selected group selection canceled.\n');

                    return;
                end


                %--------------------------------------------------%
                % FCD Adult : treated / non-treated (default: non-treated)
                %--------------------------------------------------%
                if strcmpi(lastFolderName, 'FCD') && ...
                        strcmpi(age_group, 'Adult')

                    treatment_status = select_treatment_status();

                    if isempty(treatment_status)
                        selectedFolders = {};
                        automatic_selection = false;
                        selection_mode = '';
                        age_group = '';
                        return;
                    end
                end

                %--------------------------------------------------%
                % Determine non-electroporated / electroporated
                %--------------------------------------------------%
                if include_electroporated_cells

                    folder_type = ...
                        'electroporated';


                    fprintf( ...
                        ['[SELECT] %s | %s | ', ...
                         'electroporated folders\n'], ...
                        upper(lastFolderName), ...
                        age_group);

                else

                    folder_type = ...
                        'non-electroporated';


                    fprintf( ...
                        '[SELECT] %s | %s | non-electroporated folders\n', ...
                        upper(lastFolderName), ...
                        age_group);
                end


                %--------------------------------------------------%
                % Get corresponding folder list
                %--------------------------------------------------%
                folder_names = ...
                    get_folder_list( ...
                        folder_type, ...
                        lastFolderName, ...
                        age_group, ...
                        treatment_status);


                if strcmpi(lastFolderName, 'FCD') && ...
                        strcmpi(age_group, 'Adult')
                    fprintf('[SELECT] Treatment: %s\n', treatment_status);
                end

                %--------------------------------------------------%
                % Empty list
                %--------------------------------------------------%
                if isempty(folder_names)

                    fprintf( ...
                        ['[SELECT] No pre-selected folders ', ...
                         'defined for:\n']);


                    fprintf( ...
                        '         Group : %s\n', ...
                        upper(lastFolderName));


                    fprintf( ...
                        '         Age   : %s\n', ...
                        age_group);


                    fprintf( ...
                        '         Type  : %s\n', ...
                        folder_type);


                    selectedFolders = ...
                        {};


                    return;
                end


                %--------------------------------------------------%
                % Process selected list
                %--------------------------------------------------%
                selectedFolders = ...
                    process_folder_list( ...
                        folder_names, ...
                        initial_folder);


            %======================================================%
            % JM / WT
            %======================================================%
            else

                age_group = ...
                    '';


                folder_type = ...
                    'non-electroporated';


                fprintf( ...
                    '[SELECT] %s non-electroporated folders\n', ...
                    lastFolderName);


                folder_names = ...
                    get_folder_list( ...
                        folder_type, ...
                        lastFolderName, ...
                        '');


                selectedFolders = ...
                    process_folder_list( ...
                        folder_names, ...
                        initial_folder);
            end


        %==========================================================%
        % CANCEL
        %==========================================================%
        otherwise

            automatic_selection = ...
                false;


            selection_mode = ...
                '';


            age_group = ...
                '';


            disp( ...
                'User canceled the selection. No folders selected.');


            selectedFolders = ...
                {};


            return;
    end


    %==============================================================%
    % Display selection mode
    %==============================================================%
    if strcmp( ...
            selection_mode, ...
            'preselected')

        fprintf( ...
            '[SELECT] Pre-selected folder selection.\n');


    elseif strcmp( ...
            selection_mode, ...
            'manual')

        fprintf( ...
            '[SELECT] Manual folder selection.\n');
    end


    %==============================================================%
    % Display age group
    %==============================================================%
    if ~isempty(age_group)

        fprintf( ...
            '[SELECT] Age group: %s\n', ...
            age_group);
    end


    %==============================================================%
    % Display selected folders
    %==============================================================%
    disp( ...
        'Selected folders:');


    for k = 1:numel(selectedFolders)

        disp( ...
            selectedFolders{k});
    end
end


%% ========================================================================%
% Helper Functions
% =========================================================================%

function treatment_status = select_treatment_status()
%SELECT_TREATMENT_STATUS Ask only for FCD Adult.
% The default choice is Non traités.

    choice = questdlg( ...
        'Les animaux FCD Adult sont-ils traités ?', ...
        'FCD Adult - Traitement', ...
        'Non traités', ...
        'Traités', ...
        'Cancel', ...
        'Non traités');

    switch choice
        case 'Non traités'
            treatment_status = 'non-treated';
        case 'Traités'
            treatment_status = 'treated';
        otherwise
            treatment_status = '';
    end
end


function selectedFolders = ...
    process_folder_list( ...
        folder_names, ...
        initial_folder)

    selectedFolders = ...
        {};


    for idx = 1:numel(folder_names)

        item_name = ...
            folder_names{idx};


        item_path = ...
            fullfile( ...
                initial_folder, ...
                item_name);


        if isfolder(item_path)

            fprintf( ...
                'Processing folder: %s\n', ...
                item_path);


            selectedFolders = [ ...
                selectedFolders, ...
                process_folder( ...
                    item_path)]; %#ok<AGROW>

        else

            fprintf( ...
                'Folder not found: %s\n', ...
                item_path);
        end
    end
end


function folder_names = ...
    get_folder_list( ...
        type, ...
        lastFolderName, ...
        age_group, ...
        treatment_status)

    if nargin < 4 || isempty(treatment_status)
        treatment_status = 'non-treated';
    end

    folder_names = ...
        {};


    switch upper(lastFolderName)

        %==========================================================%
        % JM
        %==========================================================%
        case 'JM'

            folder_names = {
                'jm031';
                'jm032';
                'jm038';
                'jm039';
                'jm040';
                'jm046'
            };


        %==========================================================%
        % WT
        %==========================================================%
        case 'WT'

            folder_names = {
                'an1\2024-04-03';
                'an2\2024-04-29';
                'an2\2024-04-30';
                %'an2\2024-05-02';
                %'an2\2024-05-06';
                %'an2\2024-05-07';
                'an3\2024-05-15';
                'an3\2024-05-16';
                'an3\2024-05-17';
                'an4\2024-06-07';
                'an5\2024-06-12';
                'an5\2024-06-13';
                'an5\2024-06-14';
                'an7\2024-09-24';
                'an7\2024-09-25';
                'an7\2024-09-26';
                'an7\2024-09-27';
                'an8\2024-09-26';
            };


        %==========================================================%
        % SHAM
        %==========================================================%
        case 'SHAM'

            switch lower(age_group)

                %==================================================%
                % SHAM DEVELOPMENT
                %==================================================%
                case 'development'

                    switch lower(type)

                        case 'non-electroporated'

                            folder_names = {
                                % Add SHAM Development non-electroporated
                                % recordings here.
                            };


                        case 'electroporated'

                            folder_names = {
                                % Add SHAM Development
                                % electroporated recordings here.
                            };


                        otherwise

                            folder_names = ...
                                {};
                    end


                %==================================================%
                % SHAM ADULT
                %==================================================%
                case 'adult'

                    switch lower(type)

                        case 'non-electroporated'

                            folder_names = {
                                % 'mtor38\2199\30-01-2026';
                                % 'mtor38\2206\18-02-2026';
                                % 'mtor45\2487\21-04-2026';
                                % 'mtor45\2488\22-04-2026';
                            };


                        case 'electroporated'

                            folder_names = {
                                'mtor38\2199\30-01-2026';
                                'mtor38\2206\18-02-2026';
                                'mtor45\2487\21-04-2026';
                                'mtor45\2488\22-04-2026';
                                
                                'mtor38\2206\06-02-2026';
                                'mtor41\2339\08-04-2026';
                                'mtor41\2340\08-04-2026';
                                'mtor45\2486\13-05-2026';
                            };


                        otherwise

                            folder_names = ...
                                {};
                    end


                otherwise

                    folder_names = ...
                        {};
            end


        %==========================================================%
        % FCD
        %==========================================================%
        case 'FCD'

            switch lower(age_group)

                %==================================================%
                % FCD DEVELOPMENT
                %==================================================%
                case 'development'

                    switch lower(type)

                        %------------------------------------------%
                        % FCD DEVELOPMENT - non-electroporated
                        %------------------------------------------%
                        case 'non-electroporated'

                            folder_names = {
                                'ani3\2024-06-28';
                                'ani4\2024-06-29';
                                'ani5\2024-06-27';

                                'mTor13\ani2\2024-10-22';
                                'mTor13\ani2\2024-10-24';

                                'mTor14\ani1\2024-10-22';
                                'mTor14\ani1\2024-10-23';
                                'mTor14\ani1\2024-10-24';
                                'mTor14\ani1\2024-10-25';

                                'mTor14\ani3\2024-10-24';
                                %'mTor14\ani3\2024-10-25';
                                'mTor14\ani3\2024-10-26';
                                'mTor14\ani3\2024-10-27';
                                %'mTor14\ani3\2024-10-28';

                                %'mTor15\ani5\2024-11-23';
                                'mTor15\ani5\2024-11-24';
                                'mTor15\ani5\2024-11-25';
                                'mTor15\ani5\2024-11-26';

                                'mTor16\ani3\2024-11-21';
                                %'mTor16\ani4\2024-11-21';

                                'mTor17\ani1\2024-12-17';

                                'mTor17\ani3\2024-12-19';
                                'mTor17\ani3\2024-12-21';

                                'mTor19\ani6\2025-01-31';
                            };


                        %------------------------------------------%
                        % FCD DEVELOPMENT - ELECTROPORATED
                        %------------------------------------------%
                        case 'electroporated'

                            folder_names = {
                                'mTor17\ani1\2024-12-17';
                                %'mTor17\ani1\2024-12-18';
                                %'mTor17\ani1\2024-12-19';
                                %'mTor17\ani1\2024-12-20';
                                %'mTor17\ani1\2024-12-21';
                                %'mTor17\ani2\2024-12-19';
                                %'mTor17\ani2\2024-12-20';

                                'mTor17\ani3\2024-12-19';
                                'mTor17\ani3\2024-12-20';
                                'mTor17\ani3\2024-12-21';
                                'mTor17\ani3\2024-12-22';
                                %'mTor17\ani3\2024-12-23';

                                'mTor19\ani6\2025-01-31';
                                'mTor19\ani6\2025-02-01';

                                %'mTor20\ani5\2025-01-30';
                            };


                        otherwise

                            folder_names = ...
                                {};
                    end


                %==================================================%
                % FCD ADULT
                %==================================================%
                case 'adult'

                    % Les listes historiques restent celles des non traités.
                    % Les traités disposent de listes indépendantes.
                    if strcmpi(treatment_status, 'treated')
                        switch lower(type)
                            case 'non-electroporated'
                                folder_names = {
                                    % Ajouter les enregistrements FCD Adult
                                    % traités, non électroporés ici :
                                    % 'mtorXX\XXXX\JJ-MM-AAAA';
                                };

                            case 'electroporated'
                                folder_names = {
                                    % Ajouter les enregistrements FCD Adult
                                    % traités, électroporés ici :
                                    % 'mtorXX\XXXX\JJ-MM-AAAA';

                                    'mtor46\2469\10-06-2026';
                                    'mtor46\2469\15-06-2026';
                                    'mtor46\2469\23-06-2026';

                                    'mtor46\2470\11-06-2026';

                                    'mtor46\2472\17-06-2026';
                                    'mtor46\2472\23-06-2026';



                                };

                            otherwise
                                folder_names = {};
                        end
                        return;
                    end

                    switch lower(type)

                        %------------------------------------------%
                        % FCD ADULT - non-electroporated
                        %------------------------------------------%
                        case 'non-electroporated'

                            folder_names = {

                                'mtor29\1917\27-08-2025';

                                'mtor35\2126\26-01-2026';
                            };


                        %------------------------------------------%
                        % FCD ADULT - ELECTROPORATED
                        %------------------------------------------%
                        case 'electroporated'

                            folder_names = {

                                'mtor31\1989\14-11-2025';
                                'mtor31\1989\17-11-2025';
                                'mtor31\1989\24-11-2025\TSeries-11242025-1312-gcamp-002'; % plusieurs TSeries à cette date
                                'mtor31\1989\27-11-2025';
                                'mtor31\1989\02-12-2025';
                                'mtor31\1989\11-12-2025';
                                'mtor31\1989\17-12-2025';
                                'mtor31\1989\09-01-2026';
                                'mtor31\1989\16-01-2026';
                                'mtor31\1989\21-01-2026';                                      

                                'mtor31\1992\10-11-2025\TSeries-11102025-1209-gcamp-002';
                                'mtor31\1992\14-11-2025';
                                'mtor31\1992\26-11-2025\TSeries-11262025-1020-gcamp-001';
                                'mtor31\1992\28-11-2025';
                                'mtor31\1992\03-12-2025';
                                'mtor31\1992\11-12-2025';
                                'mtor31\1992\17-12-2025';
                                'mtor31\1992\09-01-2026';
                                'mtor31\1992\15-01-2026';

                                'mtor31\1995\06-11-2025';
                                'mtor31\1995\07-11-2025';
                                'mtor31\1995\17-11-2025';
                                'mtor31\1995\25-11-2025';
                                'mtor31\1995\01-12-2025';
                                'mtor31\1995\11-12-2025';

                                'mtor35\2132\13-01-2026';
                                'mtor35\2132\22-01-2026';

                                'mtor35\2133\19-01-2026';
                                'mtor35\2133\27-01-2026';                                                               

                                'mtor35\2134\19-01-2026';
                                'mtor35\2134\27-01-2026';
                                %'mtor35\2134\05-02-2026';
                                'mtor35\2134\05-02-2026(2)';   

                                'mtor40\2308\26-02-2026';

                                %'mtor40\2309\05-03-2026';
                                'mtor40\2309\05-03-2026(2)';

                                'mtor40\2314\05-03-2026';
                                'mtor40\2314\05-03-2026(2)';
                                'mtor40\2314\20-02-2026';
                                'mtor40\2314\25-02-2026';

                                'mtor46\2469\03-06-2026\TSeries-06032026-1419-gcamp-001';
                                'mtor46\2469\03-06-2026\TSeries-06032026-1419-gcamp-002'; % Données en double
                                'mtor46\2469\10-06-2026\before\TSeries-06102026-0945-gcamp-002';
                                'mtor46\2469\15-06-2026\ before\TSeries-06152026-1519-gcamp-002';
                                'mtor46\2469\19-05-2026\TSeries-05192026-1214-gcamp-002';
                                'mtor46\2469\23-06-2026\before';
                                'mtor46\2469\26-05-2026\TSeries-05262026-1619-gcamp-002';
                                'mtor46\2469\26-05-2026\TSeries-05262026-1619-gcamp-003';

                                'mtor46\2470\04-06-2026';
                                'mtor46\2470\11-06-2026\before';

                                'mtor46\2472\09-06-2026';
                                'mtor46\2472\17-06-2026\before';
                                'mtor46\2472\23-06-2026\before';
                            };


                        otherwise

                            folder_names = ...
                                {};
                    end


                otherwise

                    folder_names = ...
                        {};
            end


        otherwise

            folder_names = ...
                {};
    end
end


function processedFolders = ...
    process_folder( ...
        folderPath, desired_subfolder)

    % Argument facultatif : les listes pré-sélectionnées continuent à
    % sélectionner before ET after lorsqu'ils existent.
    if nargin < 2
        desired_subfolder = '';
    end

    processedFolders = ...
        {};


    [~, folderName] = ...
        fileparts(folderPath);


    %==============================================================%
    % Le dossier sélectionné est déjà un dossier date
    %==============================================================%
    if is_date_format(folderName)

        processedFolders = ...
            resolve_before_after_for_date( ...
                folderPath, desired_subfolder);

        return;
    end


    %==============================================================%
    % Recherche des sous-dossiers
    %==============================================================%
    subFolders = ...
        dir(folderPath);


    for j = 1:numel(subFolders)

        subFolderName = ...
            subFolders(j).name;


        if ~subFolders(j).isdir || ...
                ismember( ...
                    subFolderName, ...
                    {'.', '..'})

            continue;
        end


        subFolderPath = ...
            fullfile( ...
                folderPath, ...
                subFolderName);


        %----------------------------------------------------------%
        % Structure mTOR
        %----------------------------------------------------------%
        if contains( ...
                folderName, ...
                'mTor', ...
                'IgnoreCase', ...
                true)

            secondLevelSubFolders = ...
                dir(subFolderPath);


            for k = 1:numel(secondLevelSubFolders)

                secondName = ...
                    secondLevelSubFolders(k).name;


                if ~secondLevelSubFolders(k).isdir || ...
                        ismember( ...
                            secondName, ...
                            {'.', '..'}) || ...
                        ~is_date_format(secondName)

                    continue;
                end


                dateFolder = ...
                    fullfile( ...
                        subFolderPath, ...
                        secondName);


                folders_to_add = ...
                    resolve_before_after_for_date( ...
                        dateFolder, desired_subfolder);


                processedFolders = [ ...
                    processedFolders, ...
                    folders_to_add]; %#ok<AGROW>
            end


        %----------------------------------------------------------%
        % Structure standard
        %----------------------------------------------------------%
        elseif is_date_format(subFolderName)

            folders_to_add = ...
                resolve_before_after_for_date( ...
                    subFolderPath, desired_subfolder);


            processedFolders = [ ...
                processedFolders, ...
                folders_to_add]; %#ok<AGROW>
        end
    end


    %==============================================================%
    % Rien trouvé -> conserver le dossier fourni
    %==============================================================%
    if isempty(processedFolders)

        processedFolders{end + 1} = ...
            [folderPath filesep];
    end
end


function isDate = ...
    is_date_format( ...
        folderName)

    isDate = ...
        false;


    if ~ischar(folderName) && ...
            ~isstring(folderName)

        return;
    end


    folderName = ...
        char(folderName);


    base = ...
        folderName;


    %==============================================================%
    % Accept suffix "_a"
    %==============================================================%
    if numel(base) >= 2 && ...
            strcmp( ...
                base(end - 1:end), ...
                '_a')

        base = ...
            base(1:end - 2);
    end


    %==============================================================%
    % Accept suffix "(2)", "(3)", ...
    %==============================================================%
    base = ...
        regexprep( ...
            base, ...
            '\(\d+\)$', ...
            '');


    if numel(base) ~= 10

        return;
    end


    %==============================================================%
    % YYYY-MM-DD
    %==============================================================%
    if ~isempty( ...
            regexp( ...
                base, ...
                '^\d{4}-\d{2}-\d{2}$', ...
                'once'))

        y = ...
            str2double(base(1:4));


        m = ...
            str2double(base(6:7));


        d = ...
            str2double(base(9:10));


        isDate = ...
            is_valid_ymd( ...
                y, ...
                m, ...
                d);

        return;
    end


    %==============================================================%
    % DD-MM-YYYY
    %==============================================================%
    if ~isempty( ...
            regexp( ...
                base, ...
                '^\d{2}-\d{2}-\d{4}$', ...
                'once'))

        d = ...
            str2double(base(1:2));


        m = ...
            str2double(base(4:5));


        y = ...
            str2double(base(7:10));


        isDate = ...
            is_valid_ymd( ...
                y, ...
                m, ...
                d);
    end
end


function ok = ...
    is_valid_ymd( ...
        y, ...
        m, ...
        d)

    ok = ...
        false;


    if any( ...
            isnan( ...
                [y, m, d]))

        return;
    end


    if y < 1900 || ...
            y > 2100

        return;
    end


    if m < 1 || ...
            m > 12

        return;
    end


    if d < 1 || ...
            d > 31

        return;
    end


    try

        datetime( ...
            y, ...
            m, ...
            d);


        ok = ...
            true;

    catch

        ok = ...
            false;
    end
end


function processedFolders = ...
    resolve_before_after_for_date( ...
        dateFolder, desired_subfolder)
%RESOLVE_BEFORE_AFTER_FOR_DATE Sélection des sous-dossiers d'une date.
% En sélection spécifique FCD Adult :
%   non-treated -> before uniquement, s'il existe ; sinon la date.
%   treated     -> after uniquement, s'il existe ; sinon la date.
% Sans filtre (listes pré-sélectionnées et autres groupes), conserver le
% comportement précédent : before et after si présents, sinon la date.

    if nargin < 2
        desired_subfolder = '';
    end

    processedFolders = {};

    % Filtre utilisé uniquement pour Specific Folders / FCD Adult.
    if ~isempty(desired_subfolder)
        targetFolder = fullfile(dateFolder, desired_subfolder);

        if isfolder(targetFolder)
            processedFolders{1} = [targetFolder filesep];
        else
            processedFolders{1} = [dateFolder filesep];
        end
        return;
    end

    % Comportement d'origine lorsqu'aucun filtre n'a été demandé.
    beforeFolder = fullfile(dateFolder, 'before');
    afterFolder  = fullfile(dateFolder, 'after');

    if isfolder(beforeFolder)
        processedFolders{end + 1} = [beforeFolder filesep];
    end

    if isfolder(afterFolder)
        processedFolders{end + 1} = [afterFolder filesep];
    end

    if isempty(processedFolders)
        processedFolders{1} = [dateFolder filesep];
    end
end
