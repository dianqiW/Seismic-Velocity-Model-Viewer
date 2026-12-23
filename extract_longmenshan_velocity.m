function result = extract_longmenshan_velocity(source, varargin)
%EXTRACT_LONGMENSHAN_VELOCITY 从文件读取速度模型，自动判断维数，按需切片。
%   在 MATLAB 中打开本文件，点击运行，或输入 extract_longmenshan_velocity。
%   窗口只在点击“保存 MAT”或“导出 PNG”时写入文件，切换预览波型不改变保存内容。
%   extract_longmenshan_velocity('ui')             % 打开图形界面
%   R = extract_longmenshan_velocity('cli')        % 粘贴路径，按提示选择
%   R = extract_longmenshan_velocity()             % 保留原命令行带返回值的用法
%   R = extract_longmenshan_velocity('CSES_VM1.0.txt')   % 仅三维模型询问
%   R = extract_longmenshan_velocity('LMS_vel(1).txt','all')
%   R = extract_longmenshan_velocity('SWChinaCVMv2.0.txt','slice','depth',10)
%   R = extract_longmenshan_velocity('CSES_VM1.0.txt','slice','lon',103.5)
%   R = extract_longmenshan_velocity('Shear_wave_velocity','slice','lat',31.1)
%
% 支持项目的 CSES、LMS、SWChinaCVM、单个 经度_纬度.mod 或整组 .mod 目录。
% 文本表可用空格、逗号或制表符，例：lon lat dep Vp Vs、x z Vp、lon lat Vs。
% 地理坐标用度，深度用 km，Vp/Vs 用 km/s。缺测为 NaN，不换算深度基准。
% 文本可用 depth(m)、Vp(m/s) 等明确标注米制单位，读取时换算为 km、km/s。
% 文本列名可在窗口中指定，顺序与数据列一致，多余的列填写 skip。
% 纯速度矩阵可加一行 Vp、Vs 或 velocity，后者默认保留原单位。无表头的
% 少列表可能是坐标表，不能确定时请加表头。vp.txt、vs.txt、velocity.txt
% 也可以直接存纯矩阵。二进制文件不能当文本读取。切片不在节点上时线性插值。
% 单个 .mod 只返回一维速度曲线。整组 .mod 请给出含这些文件的文件夹路径。
% MAT 读取 R 或顶层 Vp_km_s、Vs_km_s、Vp、Vs、velocity、vel 或 V。Vp_m_s、Vs_m_s 自动换算。
% 变量名不同时可在窗口“列序或变量”中指定，如 Vp=vp0 Vs=vs0 x=X0 z=Z0。
% MAT 无坐标时切片参数是维度号和从 1 开始的下标，例如 ('m.mat','slice',3,2)。
% 地理网格的原始顺序是 [深度, 纬度, 经度]，二维结果去掉固定轴。
% R.axis_order 给出矩阵各维的坐标字段名，R.velocity_fields 给出速度字段名。
% R.source_dimension 是输入维数，R.dimension 是输出维数。
% 命令行提取时自动保存，界面中可指定输出目录。按有效波型分存到 Vp 和 Vs 文件夹。输入
% .mod 目录时保存在该目录内。每个 MAT 包含一个速度矩阵和只含该波型的 R。
% 工作区 R 仍保留全部数据。R.saved_files.Vp 和 R.saved_files.Vs 是保存位置。
%   R = extract_longmenshan_velocity('CSES_5km.mat') % 将已有的切片分开保存
%   R = extract_longmenshan_velocity('CSES_VM1.0.txt','slice','depth',5,'OutputDir',pwd)
%   plot_longmenshan_velocity(R.saved_files.Vp)    % 只绘制 P 波
% 同名文件会自动加序号。没有注明波型的速度矩阵单独保存在 velocity 文件夹。
%
% 原有多模型查询仍可用，第四个参数为数据目录，第五个为模型 ID。
%   R = extract_longmenshan_velocity('point', [103.5 31.0], 0:2:30)
%   R = extract_longmenshan_velocity('section', [102.8 31.2; 104.5 30.4], 0:2:40)
%   R = extract_longmenshan_velocity('grid', {103:0.25:105, 30:0.25:33}, 5:5:30)
%   extract_longmenshan_velocity('uitest')   % 桌面窗口操作测试，只使用临时文件
%   extract_longmenshan_velocity('filetest') % 临时样例测试，不依赖项目数据
%   extract_longmenshan_velocity('selftest') % 项目的八个版本及文件提取测试

    % 不带输出参数直接运行时打开界面。旧脚本 R = ...() 仍走原来的问答流程。
    isCommand = nargin==1 && (ischar(source) || (isstring(source) && isscalar(source)));
    if (nargin == 0 && nargout == 0) || (isCommand && strcmpi(source,'ui'))
        win = velocity_window();
        if nargout > 0
            result = win;
        end
        return;
    end
    if nargin == 0 || (isCommand && strcmpi(source,'cli'))
        source = input('输入速度模型文件路径或 .mod 文件夹路径（可直接粘贴）> ', 's');
    elseif isnumeric(source) && isempty(source)
        source = 'point';  % 兼容旧版用 [] 指定默认查询模式的调用
    end
    if ~(ischar(source) && isrow(source) || isstring(source) && isscalar(source))
        error('Longmenshan:InvalidPath', '请输入一个模型文件或 .mod 文件夹的路径。');
    end
    source = clean_path(source);
    if strcmpi(source,'uitest')
        result = run_uitest();
        return;
    elseif strcmpi(source, 'filetest')
        result = run_filetest();
        return;
    elseif strcmpi(source,'selftest')
        result = catalog_query(source, varargin{:});
        return;
    end
    outDir = '';
    if numel(varargin) >= 2 && (ischar(varargin{end-1}) || isstring(varargin{end-1})) && ...
            strcmpi(varargin{end-1},'OutputDir')
        outDir = varargin{end};
        if ~(ischar(outDir) && isrow(outDir) || isstring(outDir) && isscalar(outDir))
            error('Longmenshan:OutputDirectory','OutputDir 应为文件夹路径。');
        end
        outDir = strtrim(char(outDir));
        varargin(end-1:end) = [];
    end
    if any(strcmpi(source, {'point','section','grid'}))
        [result,dataDir] = catalog_query(source, varargin{:});
        if isempty(outDir)
            outDir = dataDir;
        end
        result.saved_files = save_catalog_waves(result,outDir);
        return;
    end
    source = locate_model(source);
    [parent,stem,ext] = source_parts(source);
    defaultOutput = isempty(outDir);
    if defaultOutput
        outDir = parent;
    end
    data = read_source(source);
    if isfield(data,'saved_result')
        % 以 save(...,'R','Vp','Vs') 保存的切片中，坐标与深度基准记录在 R 中。
        if ~isempty(varargin) && ~(isscalar(varargin) && any(strcmpi(char(string(varargin{1})),{'all','full','1'})))
            error('Longmenshan:Not3D','已保存的切片无需再次切片，请直接传入 MAT 路径。');
        end
        result = data.saved_result;
        % 已是拆分后的单波型文件时，直接返回原路径，避免反复创建 Vp/Vp 或 Vs/Vs。
        if defaultOutput && isfield(result,'wave_type') && any(strcmp(result.wave_type,{'Vp','Vs','velocity'})) && ...
                isfield(result,'velocity_fields') && isscalar(result.velocity_fields) && ...
                endsWith(stem, ['_' result.wave_type])
            result.saved_files = struct(result.wave_type,source);
            fprintf('这是已拆分的 %s 文件，直接读取 %s\n',result.wave_type,source);
            return;
        end
        stem = regexprep(stem,'_(Vp|Vs|velocity)$','','ignorecase');
        fprintf('读取已保存的结果 %s，保留原坐标、深度和速度单位。\n',source);
    else
        result = extract_native(data, source, varargin{:});
        if strcmp(result.mode,'slice')
            stem = slice_stem(stem,result);
        elseif ~strcmpi(ext,'.mat')
            stem = sprintf('%s_%dD',stem,result.dimension);
        end
    end
    result.saved_files = save_wave_files(result,outDir,stem);
end

function source = locate_model(source)
    source = clean_path(source);
    if startsWith(source, ['~' filesep])
        source = fullfile(getenv('HOME'), source(3:end));
    end
    if isempty(source)
        error('Longmenshan:InvalidPath', '没有输入路径。');
    end
    if ~isfile(source) && ~isfolder(source) && isempty(fileparts(source))
        folders = model_directories();
        for k = 1:numel(folders)
            candidate = fullfile(folders{k}, source);
            if isfile(candidate) || isfolder(candidate)
                source = candidate;
                break;
            end
        end
    end
    if ~isfile(source) && ~isfolder(source)
        error('Longmenshan:MissingFile', '找不到 %s，请检查完整路径、文件名和扩展名。', source);
    end
    source = absolute_path(source);
end

function path = clean_path(path)
    path = strtrim(char(path));
    if numel(path) >= 2 && any(path(1) == [char(39), char(34)]) && path(end) == path(1)
        path = path(2:end-1);
    end
end

function [parent,stem,ext] = source_parts(source)
    [parent,stem,ext] = fileparts(source);
    if isfolder(source)
        parent = source;
        [~,stem] = fileparts(regexprep(source,'[\\/]+$',''));
    end
end

function folder = absolute_path(folder)
    folder = char(folder);
    if startsWith(folder,['~' filesep])
        folder = fullfile(getenv('HOME'),folder(3:end));
    elseif ~startsWith(folder,filesep) && isempty(regexp(folder,'^[a-zA-Z]:[\\/]','once'))
        folder = fullfile(pwd,folder);
    end
end

function stem = slice_stem(stem, r)
    switch lower(r.slice_axis)
        case 'depth_km'
            stem = sprintf('%s_%gkm',stem,r.slice_value);
        case 'latitude_deg'
            stem = sprintf('%s_lat%g',stem,r.slice_value);
        case 'longitude_deg'
            stem = sprintf('%s_lon%g',stem,r.slice_value);
        otherwise
            stem = sprintf('%s_%s_%g',stem,r.slice_axis,r.slice_value);
    end
end

function files = save_wave_files(r, folder, stem)
    % 内存中仍保留两种速度。写盘前先移除全部速度和旧路径，再只加入当前波型。
    waves = {'Vp','Vs','velocity'};
    fields = fieldnames(r);
    keys = cellstr(lower(string(fields)));
    omit = ismember(keys,{'vp','vs','vp_km_s','vs_km_s','velocity','vel','v', ...
                          'saved_files','wave_type','velocity_unit','velocity_fields'});
    metadata = rmfield(r,fields(omit));
    selected = cell(size(waves));
    files = struct();
    for i = 1:numel(waves)
        % 明确标注单位的字段优先。只有当该波型存在有效速度值时才写文件。
        aliases = {[waves{i} '_km_s'],waves{i}};
        if strcmp(waves{i},'velocity')
            aliases = {'velocity','vel','v'};
        end
        for j = 1:numel(aliases)
            id = find(strcmpi(fields,aliases{j}),1);
            if ~isempty(id)
                a = r.(fields{id});
                if isnumeric(a) && isreal(a) && any(isfinite(a(:)))
                    selected{i} = fields{id};
                    break;
                end
            end
        end
    end
    active = find(~cellfun('isempty',selected));
    if isempty(active)
        fprintf('%s 没有有效速度数据，未保存。\n',stem);
        return;
    end

    % 两个文件使用相同编号，重复运行不覆盖旧结果。
    folder = absolute_path(folder);
    for i = active(:).'
        subdir = fullfile(folder,waves{i});
        if ~isfolder(subdir)
            [ok,msg] = mkdir(subdir);
            if ~ok
                error('Longmenshan:OutputDirectory','无法创建 %s。%s 请用 OutputDir 指定可写目录。',subdir,msg);
            end
        end
    end
    index = 1;
    candidate = stem;
    while true
        collision = false;
        for i = active(:).'
            w = waves{i};
            path = fullfile(folder,w,[candidate '_' w '.mat']);
            files.(w) = path;
            collision = collision || isfile(path) || isfolder(path);
        end
        if ~collision
            break;
        end
        index = index+1;
        candidate = sprintf('%s_%02d',stem,index);
    end

    for i = active(:).'
        w = waves{i};
        field = selected{i};
        R = metadata;
        R.wave_type = w;
        if endsWith(field,'_km_s','IgnoreCase',true)
            R.velocity_unit = 'km/s';
            key = [w '_km_s'];
        else
            R.velocity_unit = 'source_native';
            if isfield(r,'velocity_unit') && strcmp(r.velocity_unit,'km/s')
                R.velocity_unit = 'km/s';
            end
            key = field;
        end
        R.velocity_fields = {key};
        R.(key) = r.(field);
        % 顶层 Vp 或 Vs 用于直接访问。单波型 R 供现有绘图程序读取。
        save_one_wave(files.(w),w,R);
        fprintf('%s 已保存到 %s\n',w,files.(w));
    end
end

function save_one_wave(path, wave, R)
    payload = struct('R',R);
    payload.(wave) = R.(R.velocity_fields{1});
    info = whos('payload');
    version = '-v7';
    if info.bytes >= 2^31
        version = '-v7.3';
    end
    % 先在同一目录写临时文件，完全写入后再移动到最终文件名。
    tmp = [tempname(fileparts(path)) '.mat'];
    cleanup = onCleanup(@() remove_temp_file(tmp));
    save(tmp,'-struct','payload',version);
    if isfile(path) || isfolder(path)
        error('Longmenshan:OutputExists','文件已存在，未覆盖 %s。',path);
    end
    [ok,msg] = movefile(tmp,path);
    if ~ok
        error('Longmenshan:SaveFailed','保存 %s 失败。%s',path,msg);
    end
end

function remove_temp_file(path)
    if isfile(path)
        delete(path);
    end
end

function files = save_catalog_waves(result, folder)
    % 点、测线、网格查询可能涉及多个模型，按模型和波型分别写文件。
    ids = fieldnames(result.models);
    files = struct();
    for i = 1:numel(ids)
        id = ids{i};
        r = rmfield(result,'models');
        r.model_id = id;
        model = result.models.(id);
        keys = fieldnames(model);
        for j = 1:numel(keys)
            r.(keys{j}) = model.(keys{j});
        end
        files.(id) = save_wave_files(r,folder,[id '_' result.mode]);
    end
end

function folders = model_directories()
    % 优先查找当前目录和程序所在目录，兼容本项目移动前后的存放位置。
    home = getenv('HOME');
    if isempty(home)
        home = getenv('USERPROFILE');
    end
    folders = {pwd, fileparts(mfilename('fullpath')), ...
        fullfile(home,'研一','12月','龙门山'), fullfile(home,'龙门山')};
end

function [result,data_dir] = catalog_query(mode, geometry, depth_km, data_dir, model_ids)
    if nargin < 2 || isempty(geometry)
        geometry = [103.5, 31.0];
    end
    if nargin < 3 || isempty(depth_km)
        depth_km = (0:2:30).';
    end
    if nargin < 4 || isempty(data_dir)
        folders = model_directories();
        data_dir = fileparts(mfilename('fullpath'));
        sources = model_sources();
        for k = 1:numel(folders)
            if ~isfolder(folders{k})
                continue;
            end
            entries = dir(folders{k});
            if any(ismember({entries.name}, [sources{:,2}, {'Shear_wave_velocity','Longmenshan_velocity_models'}]))
                data_dir = folders{k};
                break;
            end
        end
    end
    data_dir = char(data_dir);
    if ~isfolder(data_dir)
        error('Longmenshan:MissingDirectory', '找不到数据目录 %s。请通过第四个参数指定实际目录。', data_dir);
    end
    if strcmpi(mode, 'selftest')
        result = run_selftest(data_dir);
        return;
    end
    validateattributes(depth_km, {'numeric'}, {'real', 'finite', 'vector', 'nonempty'});
    depth_km = double(depth_km(:));
    mode = validatestring(mode, {'point', 'section', 'grid'});

    result = struct('mode', mode, 'depth_km', depth_km, 'models', struct());
    [result, query_lon, query_lat, output_size] = make_query(result, geometry);
    sources = model_sources();
    select_all = nargin < 5 || isempty(model_ids);
    if ~select_all
        requested = cellstr(string(model_ids));
        requested = requested(:);
        [known, indices] = ismember(requested, sources(:, 1));
        if ~all(known)
            error('Longmenshan:UnknownModel', '未知模型 %s。可用模型 ID 为 %s。', ...
                strjoin(requested(~known), ', '), strjoin(sources(:, 1), ', '));
        end
        sources = sources(unique(indices, 'stable'), :);
    end

    listing = dir(fullfile(data_dir, '**', '*'));
    listing = listing(~[listing.isdir]);
    missing = false(size(sources, 1), 1);
    extracted = cell(size(sources, 1), 1);
    for i = 1:size(sources, 1)
        id = sources{i, 1};
        filename = find_model_path(data_dir, listing, sources{i, 2});
        if isempty(filename)
            if ~select_all
                error('Longmenshan:MissingModel', '在 %s 中找不到 %s 的数据文件。', data_dir, id);
            end
            missing(i) = true;
            continue;
        end
        model = geographic_model(filename);
        [vp, vs] = query_model(model, query_lon, query_lat, depth_km);
        native_depth = model.z(:);
        extracted{i} = struct( ...
            'source_file', filename, ...
            'depth_reference', sources{i, 4}, ...
            'native_longitude_deg', model.lon, ...
            'native_latitude_deg', model.lat, ...
            'native_depth_range_km', [min(native_depth), max(native_depth)], ...
            'Vp_km_s', reshape(vp, output_size), ...
            'Vs_km_s', reshape(vs, output_size));
    end
    if all(missing)
        error('Longmenshan:NoModels', '未在 %s 找到可读取的模型。请先解压数据文件。', data_dir);
    end
    result.models = cell2struct(extracted(~missing), sources(~missing, 1), 1);
    if any(missing)
        warning('Longmenshan:ModelsNotFound', '目录中未找到以下模型文件：%s。', strjoin(sources(missing, 1), ', '));
    end
end

function sources = model_sources()
    % 目录中存在不同发布包用相似文件名的情况，按真实文件名与格式识别。
    sources = {
        'CSES_VM1_0',              {'CSES_VM1.0.txt', '1701759401955059800.txt'}, 'cses',    'sea_level';
        'LMS_Vp',                 {'LMS_vel.txt', 'LMS_vel(1).txt', 'LMS_vel (1).txt'}, 'lms', 'source_native';
        'SWChinaCVM_1_0_surface', {'SWChinaCVMv1.0.txt'},                         'table',   'ground_surface';
        'SWChinaCVM_1_0_sea',     {'SWChinaCVMv1.0.txt.wrst.sea_level', 'SWChinaCVMv1.0.txt.wrst.sea_level.txt'}, 'table', 'sea_level';
        'SWChinaCVM_2_0_surface', {'SWChinaCVMv2.0.txt'},                         'table',   'ground_surface';
        'SWChinaCVM_2_0_sea',     {'SWChinaCVMv2.0.txt.wrst.sea_level.txt', 'SWChinaCVMv2.0.txt.wrst.sea_level'}, 'table', 'sea_level';
        'SWChinaCVM_1_0_025_sea', {'SWChinaCVM1.0.txt'},                          'terrain', 'sea_level';
        'Li2026_Vs',              {'*.mod'},                                     'mod',     'source_native';
    };
end

function filename = find_model_path(data_dir, listing, names)
    filename = '';
    if strcmp(names{1}, '*.mod')
        primary = fullfile(data_dir, 'Shear_wave_velocity');
        if isfolder(primary) && ~isempty(dir(fullfile(primary, '*.mod')))
            filename = primary;
            return;
        end
        [~, parent_names] = cellfun(@fileparts, {listing.folder}, 'UniformOutput', false);
        matches = strcmp(parent_names, 'Shear_wave_velocity') & endsWith({listing.name}, '.mod');
        if any(matches)
            index = find(matches, 1);
            filename = listing(index).folder;
        end
        return;
    end
    matches = find(ismember({listing.name}, names));
    if ~isempty(matches)
        % 已解压的备份包可能含有相同数据，优先使用主目录的文件。
        [~, preferred] = min(cellfun(@numel, {listing(matches).folder}));
        entry = listing(matches(preferred));
        filename = fullfile(entry.folder, entry.name);
    end
end

function [result, lon, lat, shape] = make_query(result, geometry)
    ndepth = numel(result.depth_km);
    if strcmp(result.mode, 'grid')
        if ~iscell(geometry) || numel(geometry) ~= 2
            error('Longmenshan:InvalidGrid', '区域格式为 {经度向量, 纬度向量}。');
        end
        validateattributes(geometry{1}, {'numeric'}, {'real', 'finite', 'vector', 'nonempty', '>=', -180, '<=', 180});
        validateattributes(geometry{2}, {'numeric'}, {'real', 'finite', 'vector', 'nonempty', '>=', -90, '<=', 90});
        result.longitude_deg = double(geometry{1}(:));
        result.latitude_deg = double(geometry{2}(:));
        [lat, lon] = ndgrid(result.latitude_deg, result.longitude_deg);
        shape = [ndepth, size(lon, 1), size(lon, 2)];
        lon = lon(:).';
        lat = lat(:).';
        return;
    end

    validateattributes(geometry, {'numeric'}, {'real', 'finite', '2d', 'nonempty', 'ncols', 2});
    validateattributes(geometry(:, 1), {'numeric'}, {'>=', -180, '<=', 180});
    validateattributes(geometry(:, 2), {'numeric'}, {'>=', -90, '<=', 90});
    lon = double(geometry(:, 1)).';
    lat = double(geometry(:, 2)).';
    if strcmp(result.mode, 'section')
        if numel(lon) ~= 2 || all(geometry(1, :) == geometry(2, :))
            error('Longmenshan:InvalidSection', '剖面需要两个不同的 [经度 纬度] 端点。');
        end
        lon = linspace(lon(1), lon(2), 101);
        lat = linspace(lat(1), lat(2), 101);
        a = sind(diff(lat)/2).^2 + cosd(lat(1:end-1)).*cosd(lat(2:end)).*sind(diff(lon)/2).^2;
        result.distance_km = [0, cumsum(2*6371.0088*asin(sqrt(min(1, a))))];
    end
    result.longitude_deg = lon;
    result.latitude_deg = lat;
    shape = [ndepth, numel(lon)];
end

function data = read_source(path, layout)
    if nargin < 2
        layout = '';
    end
    [~, base, ext] = fileparts(path);
    leaf = [base ext];
    kind = '';
    ref = 'source_native';
    sources = model_sources();
    for j = 1:size(sources, 1)
        if any(strcmpi(leaf, sources{j, 2}))
            kind = sources{j, 3};
            ref = sources{j, 4};
            break;
        end
    end
    labels = {'depth_km', 'latitude_deg', 'longitude_deg'};
    track = [];
    unit = '';
    if ~isempty(layout) && (isfolder(path) || strcmpi(ext,'.mod'))
        error('Longmenshan:Layout','读取 MOD 时请清空自定义列序和变量名。');
    end
    if isfolder(path) || strcmpi(ext, '.mod')
        m = make_volume(read_mod(path), false);
        fmt = 'MOD (Vs)';
    elseif strcmpi(ext, '.mat')
        data = read_mat_model(path,layout);
        return;
    elseif any(strcmpi(ext, {'.zip','.rar','.7z','.gz'}))
        error('Longmenshan:Archive', '请先解压，再指定其中的模型文件或 .mod 文件夹。');
    elseif ~any(strcmpi(ext, {'','.txt','.dat','.csv','.tsv','.asc','.xyz','.sea_level'}))
        error('Longmenshan:UnsupportedType', '不支持扩展名 %s。请使用模型文本、MAT 或 .mod。', ext);
    elseif ~isempty(regexpi(leaf, 'resolution|prfCCP[-_]tomo|readme|moho', 'once'))
        error('Longmenshan:NotVelocity', '%s 是辅助资料，不能作为速度模型读取。', leaf);
    else
        [raw, header, cses, unit] = read_text_model(path, kind, layout);
        % 小型纯矩阵与少列坐标表可能同形，仅把明确的矩阵名称作为补充依据。
        if ~cses && isempty(header) && isempty(kind) && ...
                any(strcmpi(base, {'vp','vs','velocity','vel','v'}))
            header = {lower(base)};
        end
        if cses
            m = decode_cses(raw);
            fmt = 'CSES (Vp, Vs)';
        elseif isscalar(header) || (isempty(header) && size(raw, 2) > 6)
            % 纯矩阵不重排，也不猜测未注明的波型或单位。
            field = 'velocity';
            if isequal(header, {'vp'})
                field = 'Vp_km_s';
            elseif isequal(header, {'vs'})
                field = 'Vs_km_s';
            elseif ~isempty(header) && ~any(strcmp(header{1}, {'v','vel','velocity'}))
                error('Longmenshan:UnknownHeader', '矩阵表头应为 Vp、Vs 或 velocity。');
            end
            values.(field) = raw;
            data = indexed_data(values, '数值矩阵');
            if ~isempty(unit)
                data.velocity_unit = unit;
            end
            return;
        else
            [m, labels, fmt, track] = decode_table(raw, header, kind);
            if isempty(header) && size(raw,2)==5
                data.inferred_columns = 'lon lat depth Vp Vs';
            end
        end
    end
    m = validate_model(m, path);
    data.format = fmt;
    data.depth_reference = ref;
    data.labels = labels;
    data.coords = {m.z, m.lat, m.lon};
    if size(m.z, 2) > 1
        % 起伏地表的深度值要与速度数组逐元素对应。
        data.coords{1} = reshape(m.z, size(m.vp));
    end
    if strcmp(fmt,'velocity table')
        data.values = struct('velocity', m.vp);
        if ~isempty(unit)
            data.velocity_unit = unit;
        end
    else
        data.values = struct('Vp_km_s', m.vp, 'Vs_km_s', m.vs);
    end
    if ~isempty(track)
        data.track = track;
    end
end

function [names, scale, unit] = parse_heading(line)
    % 表头和手填列序遵循同一套单位规则。只有明确标明 m 或 m/s 才除以 1000。
    names = {};
    scale = [];
    unit = '';
    if isempty(line)
        return;
    end
    line = regexprep(lower(line), '^[#%\s]+|["'']', '');
    line = regexprep(line, '\s*[\[(]\s*(km|m)\s*/\s*s\s*[\])]', '_$1_s');
    line = regexprep(line, '\s*[\[(]\s*(km|m|deg)\s*[\])]', '_$1');
    line = regexprep(line, '\s*[\[(]\s*°\s*[\])]', '_deg');
    if ~isempty(regexp(line,'[\[(]','once'))
        error('Longmenshan:Units','无法识别括号内的单位。请检查表头或在“列序或变量”中指定列名与单位。');
    end
    names = regexp(strtrim(line), '[\s,;/]+', 'split');
    scale = ones(1,numel(names));
    for k = 1:numel(names)
        item = names{k};
        name = regexprep(item,'_(km_s|m_s|km|m|deg)$','');
        speed = any(strcmp(name,{'vp','vs','v','vel','velocity'}));
        horizontal = any(strcmp(name,{'x','y','dist','distance'}));
        lengthAxis = horizontal || any(strcmp(name,{'depth','dep','z'}));
        if speed && endsWith(item,{'_m','_km','_deg'}) || ...
                lengthAxis && endsWith(item,{'_m_s','_km_s','_deg'}) || ...
                any(strcmp(name,{'lon','lat','longitude','latitude'})) && endsWith(item,{'_m','_km','_m_s','_km_s'})
            error('Longmenshan:Units','列 %s 的单位和物理量不一致。',item);
        end
        if (speed && endsWith(item,'_m_s')) || (lengthAxis && endsWith(item,'_m'))
            scale(k) = 0.001;
        end
        if speed && endsWith(item,{'_m_s','_km_s'})
            unit = 'km/s';
        end
        if horizontal && endsWith(item,{'_m','_km'})
            name = strcat(name,'_km');
        end
        names{k} = name;
    end
end

function [raw, header, cses, unit] = read_text_model(path, kind, layout)
    if nargin < 3
        layout = '';
    end

    % 按行检查列数，避免 fscanf 跨行补齐而将后续节点整体错位。
    txt = strrep(fileread(path), char(65279), '');
    if any(txt == char(0))
        error('Longmenshan:Binary', '文件含二进制内容，不能按数值表读取。');
    end
    lines = regexp(txt, '\r\n?|\n', 'split');
    lines = strtrim(lines(:));
    lines(cellfun('isempty', lines)) = [];
    heading = '';
    first = 1;
    while first <= numel(lines)
        line = lines{first};
        if ~isempty(regexpi(line, '^[+-]?(\d|\.\d|nan(?![a-z0-9_])|inf(?![a-z0-9_]))', 'once'))
            break;
        end
        comment = startsWith(line, '#') || startsWith(line, '%');
        if ~comment || ~isempty(regexpi(line, '(?<![a-z])(vp|vs|velocity|vel|v)(?![a-z])', 'once'))
            heading = line;
        end
        first = first + 1;
    end
    if first > numel(lines)
        error('Longmenshan:EmptyFile', '文件没有可读的数值记录。');
    end
    if ~isempty(layout)
        heading = layout;
    end
    [header, scale, unit] = parse_heading(heading);
    lines = lines(first:end);
    lines = regexprep(lines, '\s*[#%].*$', '');
    lines(cellfun('isempty', lines)) = [];
    if any(~cellfun('isempty', regexp(lines, '^[,;]|[,;]\s*[,;]|[,;]$', 'once')))
        error('Longmenshan:MissingValue', '表格存在空字段，请用 NaN 明确标出缺测值。');
    end
    lines = regexprep(lines, '[,;]', ' ');
    widths = cellfun(@numel, regexp(lines, '\S+', 'match'));
    body = strjoin(lines(:).', ' ');
    [raw, count, ~, next] = sscanf(body, '%f');
    if count ~= sum(widths) || ~isempty(strtrim(body(next:end)))
        error('Longmenshan:UnreadableData', '发现非数值字段或损坏的记录，请检查 %s。', path);
    end
    cses = isempty(header) && widths(1) == 3 && count >= 3 && ...
        all(isfinite(raw(1:3)) & raw(1:3) >= 1 & raw(1:3) == fix(raw(1:3))) && ...
        count == 3 + sum(raw(1:3)) + 2*prod(raw(1:3));
    if cses
        return;
    end
    if strcmp(kind, 'cses') && widths(1) == 3 && isempty(header)
        error('Longmenshan:BadCSES', '网格尺寸与 CSES 的坐标、Vp 和 Vs 数据总数不匹配。');
    end
    if any(widths ~= widths(1)) || (numel(header) > 1 && numel(header) ~= widths(1))
        error('Longmenshan:ColumnCount', '表头与数据列数不一致，或数据行有缺列、多列。');
    end
    raw = reshape(raw, widths(1), []).';
    if ~isempty(scale) && any(scale ~= 1)
        raw = raw .* scale; % 纯矩阵为标量，坐标表按列换算
    end
end

function [m, labels, fmt, track] = decode_table(raw, h, kind)
    track = [];
    labels = {'depth_km','latitude_deg','longitude_deg'};
    if isempty(h)
        if size(raw, 2) == 5
            h = {'lon','lat','dep','vp','vs'};
            speeds = raw(:, 4:5);
            if ~any(speeds(:) > 1) || any(raw(:, 4) < raw(:, 5) & raw(:, 4) > 0)
                error('Longmenshan:AmbiguousTable', '不像经纬度 Vp/Vs 速度表。请确认文件内容并加表头。');
            end
        elseif size(raw, 2) == 6 && strcmp(kind, 'lms')
            h = {'lat','lon','dep','vp','avg-vp','dvp'};
        else
            error('Longmenshan:AmbiguousTable', ...
                '无法确定各列含义。请在“列序或变量”中填写 x z Vp、lon lat depth Vs 等，纯矩阵填 Vp、Vs 或 velocity。也可在源文件中添加表头。');
        end
    end
    ix = column_id(h, {'lon','longitude','x','distance','dist','x_km','distance_km','dist_km'});
    iy = column_id(h, {'lat','latitude','y','y_km'});
    iz = column_id(h, {'dep','depth','z'});
    ip = column_id(h, {'vp'});
    is = column_id(h, {'vs'});
    generic = isempty([ip is]);
    if generic
        ip = column_id(h, {'velocity','vel','v'});
    end
    if isempty([ip is]) || isempty([ix iy iz])
        error('Longmenshan:UnknownHeader', '请在表头中标明坐标及 Vp、Vs 或 velocity 列。');
    end
    % 未提供的坐标只用于内部占位，不向用户输出虚构的坐标。
    a = [zeros(size(raw, 1), 3), nan(size(raw, 1), 2)];
    ids = {ix, iy, iz, ip, is};
    for k = 1:5
        if ~isempty(ids{k})
            a(:, k) = raw(:, ids{k});
        elseif k <= 3
            labels{4-k} = '';
        end
    end
    if ~isempty(ix) && any(strcmp(h{ix}, {'x','distance','dist','x_km','distance_km','dist_km'}))
        labels{3} = h{ix};
    end
    if ~isempty(iy) && any(strcmp(h{iy},{'y','y_km'}))
        labels{2} = h{iy};
    end
    if any(~isfinite(a(:, 1:3)), 'all') || ...
            (strcmp(labels{3}, 'longitude_deg') && any(abs(a(:, 1)) > 180)) || ...
            (strcmp(labels{2}, 'latitude_deg') && any(abs(a(:, 2)) > 90))
        error('Longmenshan:InvalidAxes', '坐标有缺失或超出经纬度范围，请核对表头及坐标顺序。');
    end
    fmt = 'Vp/Vs table';
    if generic
        fmt = 'velocity table';
    elseif isempty(is)
        fmt = 'Vp table';
    elseif isempty(ip)
        fmt = 'Vs table';
    end
    if isequal(h, {'lat','lon','depth','vp','avg-vp','dvp'})
        fmt = 'LMS (Vp)';
    end
    % 斜测线的经纬度同时变化，仍只有一个水平自由度。
    if isequal(labels, {'depth_km','latitude_deg','longitude_deg'}) && range_nonzero(a(:,3))
        [xy, ~, station] = unique(a(:,1:2), 'rows');
        if range_nonzero(xy(:,1)) && range_nonzero(xy(:,2)) && rank(xy-xy(1,:), 1e-8) == 1
            track = xy;
            a(:,1:2) = [station, zeros(size(station))];
            labels = {'depth_km','','station'};
        end
    end
    % 0.25° 版有 12 个公共层位和一个随位置变化的地表，不能用全局 unique(z) 展开。
    terrain = ~generic && isequal(labels,{'depth_km','latitude_deg','longitude_deg'}) && ...
        numel(unique(a(:,3))) > 13 && ...
        size(a,1) == 13*numel(unique(a(:,1)))*numel(unique(a(:,2))) && ...
        nnz(ismember(a(:,3), [0:5:40 50 60 70])) == 12*size(a,1)/13;
    if terrain
        fmt = 'SWChinaCVM (local surface)';
    end
    m = make_volume(a, terrain);
end

function yes = range_nonzero(v)
    yes = min(v) < max(v);
end

function id = column_id(names, aliases)
    id = find(ismember(names, aliases));
    if numel(id) > 1
        error('Longmenshan:DuplicateColumn', '同一物理量有多列，请只保留一个 %s 字段。', aliases{1});
    end
end

function data = indexed_data(values, fmt)
    fields = fieldnames(values);
    a = values.(fields{1});
    n = ndims(a);
    data.format = fmt;
    data.depth_reference = 'source_native';
    data.values = values;
    for k = 1:n
        data.labels{k} = sprintf('dim%d', k);
        data.coords{k} = (1:size(a,k)).';
    end
end

function key = wave_kind(name)
    switch lower(name)
        case {'vp_km_s','vp','vp_m_s'}
            key = 'Vp';
        case {'vs_km_s','vs','vs_m_s'}
            key = 'Vs';
        otherwise
            key = 'velocity';
    end
end

function validate_waves(values)
    names = fieldnames(values);
    kinds = cellfun(@wave_kind,names,'UniformOutput',false);
    if numel(unique(kinds)) ~= numel(kinds)
        error('Longmenshan:AmbiguousMat','MAT 中有多个同类速度变量。请为每个波型只保留一个矩阵。');
    end
    sz = size(values.(names{1}));
    for i = 1:numel(names)
        v = values.(names{i});
        if ~isnumeric(v) || ~isreal(v) || isempty(v) || ndims(v)>3 || isscalar(v) || ~isequal(size(v),sz)
            error('Longmenshan:BadMat','速度矩阵应为尺寸一致的一至三维实数数组。');
        end
    end
end

function check_vector(v,name)
    if ~isnumeric(v) || ~isreal(v) || ~isvector(v) || isempty(v) || any(~isfinite(v(:))) || ...
            ~(all(diff(double(v(:)))>0) || all(diff(double(v(:)))<0))
        error('Longmenshan:BadMatAxis','坐标 %s 应为有限且严格单调的数值向量。',name);
    end
    if (any(strcmpi(name,{'lat','latitude_deg','latitude'})) && any(abs(v(:))>90)) || ...
            (any(strcmpi(name,{'lon','longitude_deg','longitude'})) && any(abs(v(:))>180))
        error('Longmenshan:BadMatAxis','%s 超出经纬度范围，请核对坐标与单位。',name);
    end
end

function data = restore_result(r,fields)
    % 本程序保存的 R 已记录每一维的含义，按实际轴名读回，不用长度重新猜。
    labels = reshape(cellstr(string(r.axis_order)),1,[]);
    n = numel(labels);
    if ~ismember(n,1:3) || ~isequal(double(r.dimension),n) || ...
            numel(unique(labels)) ~= n || ~all(isfield(r,labels))
        error('Longmenshan:BadMatAxis','R.axis_order、维数与实际坐标字段不匹配。');
    end
    for i = 1:numel(fields)
        values.(fields{i}) = r.(fields{i});
    end
    validate_waves(values);
    a = values.(fields{1});
    if n==1 && isvector(a)
        for i = 1:numel(fields)
            v = values.(fields{i});
            values.(fields{i}) = v(:);
            r.(fields{i}) = v(:);
        end
        a = a(:);
    end
    if nnz(size(a)>1) ~= n || any(size(a,1:n)<2)
        error('Longmenshan:BadMatAxis','R 的矩阵尺寸与轴数不一致。');
    end
    if ~isfield(r,'format')
        r.format = 'MAT';
    end
    if ~isfield(r,'depth_reference')
        r.depth_reference = 'source_native';
    end
    data.format = r.format;
    data.depth_reference = r.depth_reference;
    data.values = values;
    data.labels = labels;
    if isfield(r,'velocity_unit')
        data.velocity_unit = r.velocity_unit;
    end
    for k = 1:n
        v = r.(labels{k});
        if isvector(v)
            check_vector(v,labels{k});
            if numel(v) ~= size(a,k)
                error('Longmenshan:BadMatAxis','%s 的长度应为 %d。',labels{k},size(a,k));
            end
            data.coords{k} = double(v(:));
        elseif k==1 && strcmp(labels{k},'depth_km') && isnumeric(v) && isreal(v) && ...
                isequal(size(v),size(a)) && all(isfinite(v(:))) && all(diff(v,1,1)>0,'all') && ...
                (n==2 || (isequal(labels,{'depth_km','latitude_deg','longitude_deg'}) && ...
                all(ismember(fields,{'Vp_km_s','Vs_km_s'}))))
            data.coords{k} = double(v); % 起伏地表的深度逐列变化
        else
            error('Longmenshan:BadMatAxis','坐标 %s 的尺寸或深度顺序有误。',labels{k});
        end
    end
    if n < 3
        r.axis_order = labels;
        active = cellfun(@(f) any(isfinite(values.(f)),'all'),fields);
        r.velocity_fields = reshape(fields(active),1,[]);
        if isempty(r.velocity_fields)
            error('Longmenshan:NoData','MAT 中没有有效速度数据。');
        end
        data.saved_result = r;
    end
end

function [names,chosen] = mat_bind(info,layout,aliases)
    % 只选择指定的顶层数值变量，不执行用户填写的表达式。
    items = regexp(regexprep(strtrim(layout),'\s*=\s*','='),'[\s,;]+','split');
    allNames = {info.name};
    names = cell(1,numel(items));
    ids = zeros(size(names));
    axesNames = [aliases{:}];
    valid = [{'vp','vs','vp_km_s','vs_km_s','vp_m_s','vs_m_s','v','vel','velocity'},axesNames];
    for j = 1:numel(items)
        pair = strsplit(items{j},'=','CollapseDelimiters',false);
        if numel(pair)~=2 || ~any(strcmpi(pair{1},valid)) || ~isvarname(pair{2})
            error('Longmenshan:MatMapping','MAT 变量写法示例为 Vp=vp0 Vs=vs0 x=x1 z=z1。右边填写文件中的原变量名。');
        end
        k = find(strcmp(allNames,pair{2}),1);
        if isempty(k)
            error('Longmenshan:MatMapping','MAT 中找不到 %s，请核对变量名和大小写。',pair{2});
        end
        ids(j) = k;
        names{j} = pair{1};
    end
    if numel(unique(ids))~=numel(ids) || numel(unique(lower(string(names))))~=numel(names)
        error('Longmenshan:MatMapping','每个名称和每个原始变量只能指定一次。');
    end
    % 只手工指定速度时，仍查找同文件的标准坐标轴。手填坐标时以所填各轴为准。
    if ~any(ismember(cellstr(lower(string(names))),axesNames))
        known = reshape(ismember(cellstr(lower(string(allNames))),axesNames),1,[]);
        extra = find(known & ~ismember(1:numel(info),ids));
        names = [names,allNames(extra)];
        ids = [ids,extra];
    end
    chosen = info(ids);
end

function out = mat_fields(path,info,names)
    native = {info.name};
    loaded = load(path,'-mat',native{:});
    for k = 1:numel(names)
        out.(names{k}) = loaded.(native{k});
    end
end

function data = read_mat_model(path,layout)
    info = whos('-file',path);
    names = {info.name};
    aliases = {{'depth_km','depth','dep','z','z_km','depth_m','z_m'}, ...
               {'latitude_deg','latitude','lat','y','y_km','y_m'}, ...
               {'longitude_deg','longitude','lon','x','x_km','x_m','distance_km','distance','distance_m'}};
    if ~isempty(layout)
        [names,info] = mat_bind(info,layout,aliases);
    elseif any(strcmp(names,'R') & strcmp({info.class},'struct'))
        loaded = load(path,'R');
        r = loaded.R;
        if isstruct(r) && isscalar(r) && isfield(r,'axis_order') && isfield(r,'dimension')
            inR = fieldnames(r);
            fields = inR(ismember(cellstr(lower(string(inR))), ...
                     {'vp_km_s','vs_km_s','vp','vs','velocity','vel','v'}));
            if ~isempty(fields)
                data = restore_result(r,fields);
                return;
            end
        end
    end
    keys = reshape(cellstr(lower(string(names))), 1, []);
    keep = ismember(keys, {'vp_km_s','vs_km_s','vp_m_s','vs_m_s','vp','vs','velocity','vel','v'});
    if ~any(keep)
        listing = strjoin(names(1:min(10,numel(names))),', ');
        error('Longmenshan:NoVelocity', ...
            '未找到已知速度变量。MAT 顶层变量包括 %s。请在“列序或变量”中填写对应关系，例如 Vp=vp0，然后点击读取。',listing);
    end
    if any(keep & ~ismember({info.class}, {'single','double','int16','uint16','int32','uint32','uint8','int8','int64','uint64'}))
        error('Longmenshan:BadMat', '速度变量必须是数值矩阵。');
    end
    fields = names(keep);
    values = mat_fields(path,info(keep),fields);
    for k = 1:numel(fields)
        key = fields{k};
        if endsWith(key,'_m_s','IgnoreCase',true)
            name = [wave_kind(key) '_km_s'];
            if isfield(values,name)
                error('Longmenshan:AmbiguousMat','同一波型有多个速度变量，请只保留一个。');
            end
            values.(name) = double(values.(key))/1000;
            values = rmfield(values,key);
        end
    end
    fields = fieldnames(values);
    a = values.(fields{1});
    validate_waves(values);
    data = indexed_data(values, 'MAT');
    % 无坐标时按矩阵原维次返回；有坐标时核对轴长，唯一匹配才调整轴标签。
    ids = [];
    for k = 1:3
        id = column_id(keys, aliases{k});
        if ~isempty(id)
            ids(end+1) = id; %#ok<AGROW>
        end
    end
    if isempty(ids)
        return;
    end
    axis_names = names(ids);
    matAxes = mat_fields(path,info(ids),axis_names);
    coords = cell(size(ids));
    for k = 1:numel(ids)
        vec = matAxes.(axis_names{k});
        check_vector(vec,axis_names{k});
        coords{k} = double(vec(:));
        if endsWith(axis_names{k},'_m','IgnoreCase',true)
            coords{k} = coords{k}/1000;
            axis_names{k} = [lower(axis_names{k}(1:end-2)) '_km'];
        end
    end
    lengths = cellfun(@numel, coords);
    % 标量如 depth_km=5 是固定位置，不占用二维矩阵的一个活动维度。
    fixed = find(lengths==1);
    for j = fixed(:).'
        data.fixed.(axis_names{j}) = coords{j};
    end
    axis_names(fixed) = [];
    coords(fixed) = [];
    lengths(fixed) = [];
    n = numel(lengths);
    if n==0
        return;
    end
    sz = size(a);
    active = find(sz>1);
    if n > numel(active)
        error('Longmenshan:BadMatAxis','MAT 速度数组维数与坐标不符。');
    end
    order = perms(active);
    choices = unique(order(:,1:n),'rows');
    fits = all(reshape(sz(choices),size(choices)) == lengths,2);
    if n==numel(active) && isequal(sz(active),lengths)
        dims = active; % 同长轴按约定的 [z,y,x] 相对次序，对应关系显示在窗口中
    elseif nnz(fits)==1
        dims = choices(fits,:);
    else
        error('Longmenshan:BadMatAxis','MAT 坐标长度无法唯一对应矩阵，请按 [深度, 纬度, 经度] 排列并提供完整坐标轴。');
    end

    data.labels(dims) = axis_names;
    data.coords(dims) = coords;
end

function r = extract_native(data, path, varargin)
    fields = fieldnames(data.values);
    sz = size(data.values.(fields{1}), 1:numel(data.labels));
    active = sz > 1;
    dim = nnz(active);
    if dim == 0
        error('Longmenshan:NoModel', '只找到一个孤立节点，无法构成速度剖面或网格。');
    end
    r.source_file = path;
    r.format = data.format;
    r.depth_reference = data.depth_reference;
    if isfield(data,'velocity_unit')
        r.velocity_unit = data.velocity_unit;
    end
    if isfield(data,'inferred_columns')
        r.inferred_columns = data.inferred_columns;
    end
    r.source_dimension = dim;
    r.source_size = sz(active);
    r.mode = 'all';
    if isempty(varargin)
        fprintf('读取 %s。\n', path);
        fprintf('识别为 %s，%d 维，尺寸 %s，坐标顺序 %s。\n', data.format, dim, ...
            mat2str(r.source_size), strjoin(data.labels(active), ', '));
        if dim == 3
            while true
                action = strtrim(input('1 提取全部三维数据，2 提取一个二维切片 > ', 's'));
                if any(strcmpi(action, {'1','all','2','slice'}))
                    break;
                end
                fprintf('请输入 1 或 2。\n');
            end
        else
            action = 'all';
        end
    else
        action = char(string(varargin{1}));
    end
    if any(strcmpi(action, {'slice','2'}))
        if dim ~= 3
            error('Longmenshan:Not3D', '输入已经是 %d 维模型。请只传入路径，直接提取。', dim);
        end
        if numel(varargin) <= 1
            [ax, value] = ask_slice(data);
        elseif numel(varargin) == 3
            ax = axis_number(data.labels, varargin{2});
            value = varargin{3};
            check_position(data, ax, value);
        else
            error('Longmenshan:SliceUsage', '切片调用格式为 (文件路径, ''slice'', 轴名, 坐标值)。');
        end
        r.mode = 'slice';
        r.slice_axis = data.labels{ax};
        r.slice_value = double(value);
        data = slice_native(data, ax, double(value));
        active(ax) = false;
    elseif ~any(strcmpi(action, {'all','full','1'})) || numel(varargin) > 1
        error('Longmenshan:InvalidAction', '提取方式为 ''all'' 或 ''slice''。');
    end
    r.dimension = nnz(active);
    r.axis_order = data.labels(active);
    shape = sz(active);
    if isscalar(shape)
        shape = [shape 1];  % 单个 .mod 如实返回一维剖面
    end
    if isfield(data, 'shared_depths')
        shape(1) = numel(data.coords{1});
        r.depth_sampling = 'shared_levels';
    end
    for k = 1:numel(data.labels)
        if ~isempty(data.labels{k})
            coord = data.coords{k};
            if ~isvector(coord)
                coord = reshape(coord, shape);
            end
            r.(data.labels{k}) = coord;
        end
    end
    if isfield(data, 'track')
        r.longitude_deg = data.track(:,1);
        r.latitude_deg = data.track(:,2);
    end
    if isfield(data, 'fixed')
        name = fieldnames(data.fixed);
        for i = 1:numel(name)
            r.(name{i}) = data.fixed.(name{i});
        end
    end
    available = false(size(fields));
    for k = 1:numel(fields)
        v = data.values.(fields{k});
        r.(fields{k}) = reshape(v, shape);
        available(k) = any(isfinite(v(:)));
    end
    r.velocity_fields = fields(available).';
    if ~any(available)
        error('Longmenshan:NoData', '所选位置没有有效速度数据，请检查模型覆盖范围和切片位置。');
    end
    if isempty(varargin)
        fprintf('已提取 %d 维数据，尺寸 %s，坐标顺序 %s，速度字段 %s。\n', ...
            r.dimension, mat2str(shape), strjoin(r.axis_order, ', '), strjoin(r.velocity_fields, ', '));
    end
end

function [ax, value] = ask_slice(data)
    for k = 1:3
        a = data.coords{k};
        label = data.labels{k};
        switch lower(label)
            case {'depth_km','depth','dep'}
                label = sprintf('深度 %s（水平切片）', data.labels{k});
            case {'latitude_deg','latitude','lat'}
                label = sprintf('纬度 %s（东西向剖面）', data.labels{k});
            case {'longitude_deg','longitude','lon'}
                label = sprintf('经度 %s（南北向剖面）', data.labels{k});
        end
        fprintf('  %d 固定 %s，范围 %.10g 到 %.10g\n', k, label, min(a(:)), max(a(:)));
    end
    while true
        choice = input('选择固定轴编号或轴名 > ', 's');
        try
            ax = axis_number(data.labels, choice);
            break;
        catch err
            fprintf('%s\n', err.message);
        end
    end
    while true
        value = str2double(input(sprintf('输入 %s 的值 > ', data.labels{ax}), 's'));
        try
            check_position(data, ax, value);
            return;
        catch err
            fprintf('%s\n', err.message);
        end
    end
end

function ax = axis_number(labels, choice)
    key = strtrim(char(string(choice)));
    ax = find(strcmpi(key, labels));
    if isempty(ax)
        groups = {{'depth_km','depth','dep','z','z_km'}, {'latitude_deg','latitude','lat','y','y_km'}, ...
                  {'longitude_deg','longitude','lon','x','x_km'}};
        for k = 1:3
            if any(strcmpi(key, groups{k}))
                ax = find(ismember(cellstr(lower(string(labels))), groups{k}));
                break;
            end
        end
    end
    if isempty(ax)
        ax = str2double(key);
    end
    if ~isscalar(ax) || ~isreal(ax) || ~ismember(ax, 1:3)
        error('Longmenshan:InvalidAxis', '切片轴可选 1、2、3 或 %s。', strjoin(labels, ', '));
    end
end

function check_position(data, ax, value)
    a = data.coords{ax};
    lo = min(a(:));
    hi = max(a(:));
    if ~isnumeric(value) || ~isreal(value) || ~isscalar(value) || ~isfinite(value) || ...
            double(value) < lo-1e-9 || double(value) > hi+1e-9
        error('Longmenshan:OutOfRange', '%s 需要一个 %.10g 到 %.10g 之间的实数。', data.labels{ax}, lo, hi);
    end
    if startsWith(data.labels{ax}, 'dim') && fix(value) ~= value
        error('Longmenshan:InvalidIndex', '没有物理坐标时，请输入从 1 开始的整数下标。');
    end
    if isvector(a) && ~(all(diff(a)>0) || all(diff(a)<0))
        error('Longmenshan:UnsortedAxis', '切片轴的坐标必须严格单调。');
    end
end

function data = slice_native(data, ax, value)
    terrain = ~isvector(data.coords{1});
    if terrain && ax == 1
        data = slice_terrain(data, ax, value);
        return;
    end
    a = data.coords{ax};
    if a(1) > a(end)
        t = numel(a)+1-grid_index(flipud(a(:)), value);
    else
        t = grid_index(a, value);
    end
    if ~isfinite(t)
        error('Longmenshan:OutOfRange', '所选位置超出坐标轴范围。');
    end
    if terrain && t ~= fix(t)
        data = slice_terrain(data, ax, value);
        return;
    end
    left = {':',':',':'};
    right = left;
    left{ax} = floor(t);
    right{ax} = ceil(t);
    f = t-floor(t);
    fields = fieldnames(data.values);
    for k = 1:numel(fields)
        v = data.values.(fields{k});
        plane = v(left{:});
        if f ~= 0  % 精确命中时不访问相邻层，避免 0 * NaN 污染节点。
            plane = (1-f).*double(plane) + f.*double(v(right{:}));
        end
        data.values.(fields{k}) = plane;
    end
    if terrain
        z = data.coords{1};
        data.coords{1} = z(left{:});
    end
    data.coords{ax} = value;
end

function data = slice_terrain(data, ax, value)
    % 不同位置的同一层号不一定是同一深度，先按实际深度采样。
    z = data.coords{1};
    m.z = reshape(z, size(z,1), []);
    m.lat = data.coords{2};
    m.lon = data.coords{3};
    % 单波型地形模型可能从已拆分的 MAT 读入，仅在内部补齐插值所需的空列。
    hasP = isfield(data.values,'Vp_km_s');
    hasS = isfield(data.values,'Vs_km_s');
    m.vp = nan(size(z));
    m.vs = m.vp;
    if hasP
        m.vp = data.values.Vp_km_s;
    end
    if hasS
        m.vs = data.values.Vs_km_s;
    end
    data.coords{ax} = value;
    if ax ~= 1
        % 两个原始剖面之间的竖切面采用全区公共层位，不虚构地表节点。
        [depths, ~, ids] = unique(z(:));
        data.coords{1} = depths(accumarray(ids,1) == size(m.z,2));
        data.shared_depths = true;
        fprintf('切面位于相邻网格之间，按 %d 个公共深度层插值。\n', numel(data.coords{1}));
    end
    [lat, lon] = ndgrid(data.coords{2}, data.coords{3});
    [vp,vs] = query_model(m, lon(:).', lat(:).', data.coords{1});
    if hasP
        data.values.Vp_km_s = vp;
    end
    if hasS
        data.values.Vs_km_s = vs;
    end
end

function model = geographic_model(filename)
    % 旧接口也走同一个解析器，仅在需要三维插值时要求每个轴至少两个节点。
    data = read_source(filename);
    if ~isequal(data.labels, {'depth_km','latitude_deg','longitude_deg'}) || ...
            ~isfield(data.values, 'Vp_km_s') || any(size(data.values.Vp_km_s, 1:3) < 2)
        error('Longmenshan:NotVolume', '点、剖面和网格插值需要三维经纬度模型。');
    end
    model.lon = data.coords{3};
    model.lat = data.coords{2};
    model.z = reshape(data.coords{1}, size(data.coords{1},1), []);
    model.vp = data.values.Vp_km_s;
    model.vs = data.values.Vs_km_s;
end

function model = decode_cses(raw)
    % 已核对文件头和总数。深度索引最快，随后是经度，最后是纬度。
    nlat = raw(1);
    nlon = raw(2);
    nz = raw(3);
    n = nz*nlat*nlon;
    first = 4+nlat+nlon+nz;
    model.lat = raw(4:3+nlat);
    model.lon = raw(4+nlat:3+nlat+nlon);
    model.z = raw(4+nlat+nlon:first-1);
    if any(abs(model.lat) > 90) || any(abs(model.lon) > 180)
        error('Longmenshan:BadCSES', 'CSES 经纬度超出范围，请检查文件头和坐标顺序。');
    end
    model.vp = permute(reshape(raw(first:first+n-1), [nz, nlon, nlat]), [1, 3, 2]);
    model.vs = permute(reshape(raw(first+n:end), [nz, nlon, nlat]), [1, 3, 2]);
end

function model = validate_model(model, filename)
    if any(~isfinite([model.lon(:); model.lat(:)])) || any(diff(model.lon) <= 0) || any(diff(model.lat) <= 0)
        error('Longmenshan:InvalidAxes', '模型的水平坐标有误：%s。', filename);
    end
    if any(~isfinite(model.z(:))) || any(any(diff(model.z, 1, 1) <= 0))
        error('Longmenshan:InvalidDepth', '深度节点缺失、重复或未按深度递增：%s。', filename);
    end
    model.vp(~isfinite(model.vp) | model.vp <= 0) = NaN;
    model.vs(~isfinite(model.vs) | model.vs <= 0) = NaN;
end

function raw = read_mod(path)
    if isfolder(path)
        files = dir(fullfile(path, '*'));
        files = files(~[files.isdir] & ~startsWith({files.name}, '.') & endsWith({files.name}, '.mod', 'IgnoreCase', true));
    else
        files = dir(path);
    end
    if isempty(files)
        error('Longmenshan:NoMOD', '此目录下没有 .mod。对于文本或 MAT，请输入完整文件名。');
    end
    records = cell(numel(files), 1);
    for i = 1:numel(files)
        [~, stem] = fileparts(files(i).name);
        xy = str2double(strsplit(stem, '_', 'CollapseDelimiters', false));
        if numel(xy) ~= 2 || ~isreal(xy) || any(~isfinite(xy)) || any(abs(xy) > [180 90])
            error('Longmenshan:InvalidModName', '文件名应为 经度_纬度.mod，无法解析 %s。', files(i).name);
        end
        [profile, header] = read_text_model(fullfile(files(i).folder, files(i).name), 'mod');
        if size(profile, 2) ~= 2 || (~isempty(header) && ~isequal(header, {'depth','vs'}))
            error('Longmenshan:InvalidMOD', '%s 应为深度、Vs 两列。', files(i).name);
        end
        records{i} = [repmat(xy(:).', size(profile,1), 1), profile(:,1), nan(size(profile,1),1), profile(:,2)];
    end
    raw = vertcat(records{:});
end

function model = make_volume(raw, terrain)
    [model.lon, ~, ix] = unique(raw(:, 1));
    [model.lat, ~, iy] = unique(raw(:, 2));
    grid_size = [numel(model.lat), numel(model.lon)];
    if terrain
        % 0.25° 版每个位置有 12 个固定深度和 1 个独立的地表节点。
        % 有 4 个地表节点的深度为正。逐列排序，并同步排列两种速度。
        column = sub2ind(grid_size, iy, ix);
        ncols = prod(grid_size);
        nz = 13;
        if any(accumarray(column, 1, [ncols, 1]) ~= nz)
            error('Longmenshan:InvalidTerrain', '0.25° 模型的每个经纬度点应有 13 个深度节点。');
        end
        [~, order] = sortrows([column, raw(:, 3)], [1, 2]);
        model.z = reshape(raw(order, 3), nz, ncols);
        model.vp = reshape(raw(order, 4), [nz, grid_size]);
        model.vs = reshape(raw(order, 5), [nz, grid_size]);
        return;
    end
    [z, ~, iz] = unique(raw(:, 3));
    sz = [numel(z), grid_size];
    if prod(sz) > max(1e6, 100*size(raw,1))
        error('Longmenshan:SparseGrid', '坐标过于稀疏或各列深度不一致，无法安全构造规则网格。请核对坐标列和层位。');
    end
    flat = sub2ind(sz, iz, iy, ix);
    if numel(unique(flat)) ~= numel(flat)
        error('Longmenshan:DuplicateNodes', '模型表格中存在重复的经纬度和深度节点。');
    end
    model.z = z;
    model.vp = nan(sz);
    model.vs = nan(sz);
    model.vp(flat) = raw(:, 4);
    if size(raw, 2) == 5
        model.vs(flat) = raw(:, 5);
    end
end

function [vp, vs] = query_model(model, lon, lat, depth)
    xp = grid_index(model.lon, lon);
    yp = grid_index(model.lat, lat);
    in_grid = isfinite(xp) & isfinite(yp);
    vp = nan(numel(depth), numel(lon));
    vs = vp;
    if ~any(in_grid)
        return;
    end

    xp = xp(in_grid);
    yp = yp(in_grid);
    fx = xp - floor(xp);
    fy = yp - floor(yp);
    lons = [floor(xp); ceil(xp); floor(xp); ceil(xp)];
    lats = [floor(yp); floor(yp); ceil(yp); ceil(yp)];
    weights = [(1-fx).*(1-fy); fx.*(1-fy); (1-fx).*fy; fx.*fy];
    ny = numel(model.lat);
    nx = numel(model.lon);
    columns = sub2ind([ny, nx], lats, lons);
    [required, ~, indices] = unique(columns(weights > 0));
    % 每个被用到的垂向剖面只插值一次，然后在水平方向做双线性插值。
    nz = size(model.z, 1);
    vp_columns = reshape(model.vp, nz, []);
    vs_columns = reshape(model.vs, nz, []);
    sampled_p = nan(numel(depth), numel(required));
    sampled_s = sampled_p;
    % 规则深度网格只需定位一次，起伏地表模型使用各列自己的深度轴。
    common_z = size(model.z, 2) == 1;
    if common_z
        ids = grid_index(model.z, depth);
    end
    for j = 1:numel(required)
        k = required(j);
        if ~common_z
            ids = grid_index(model.z(:, k), depth);
        end
        valid = isfinite(ids);
        if ~any(valid)
            continue;
        end
        lo = floor(ids(valid));
        hi = ceil(ids(valid));
        f = ids(valid) - lo;
        sampled_p(valid, j) = (1-f).*vp_columns(lo, k) + f.*vp_columns(hi, k);
        sampled_s(valid, j) = (1-f).*vs_columns(lo, k) + f.*vs_columns(hi, k);
    end

    lookup = zeros(size(weights));
    lookup(weights > 0) = indices;
    p = zeros(numel(depth), numel(xp));
    s = p;
    for corner = 1:4
        present = weights(corner, :) > 0;
        if any(present)
            q = lookup(corner, present);
            w = weights(corner, present);
            p(:, present) = p(:, present) + sampled_p(:, q).*w;
            s(:, present) = s(:, present) + sampled_s(:, q).*w;
        end
    end
    vp(:, in_grid) = p;
    vs(:, in_grid) = s;
end

function idx = grid_index(axis, values)
    if numel(axis) < 2 || any(diff(axis) <= 0)
        error('Longmenshan:UnsortedAxis', '坐标轴至少需要两个严格递增的节点。');
    end
    % 允许数值舍入误差，但不在网格外外推。
    tolerance = 1e-9;
    values(abs(values - axis(1)) < tolerance) = axis(1);
    values(abs(values - axis(end)) < tolerance) = axis(end);
    idx = interp1(axis(:), (1:numel(axis)).', values(:), 'linear', NaN);
    idx = reshape(idx, size(values));
    nearest = round(idx);
    close_to_node = abs(idx - nearest) < tolerance;
    idx(close_to_node) = nearest(close_to_node);
end

function report = run_selftest(data_dir)
    % 对照值来自本批原文件的指定节点或相邻节点的手算均值。
    % 仅自检用。正常提取时不使用这些数值。
    xy = [103.5 31; 103.5 30.85; 103 31.1; 108 21; 97.5 21; 120 40];
    z = [10; 2.5; -1.083; 0.03; 121];
    sources = model_sources();
    r = catalog_query('point', xy, z, data_dir, sources(:, 1));
    % 每行依次给出模型、深度序号、位置序号、预期 Vp、预期 Vs。
    cases = {
        'CSES_VM1_0',              1, 1, 5.920,  3.325;
        'LMS_Vp',                  1, 2, 5.8344, NaN;
        'SWChinaCVM_1_0_surface',  1, 1, 5.821,  3.460;
        'SWChinaCVM_1_0_sea',      1, 1, 5.904,  3.528;
        'SWChinaCVM_2_0_surface',  1, 1, 5.6635, 3.2575;
        'SWChinaCVM_2_0_sea',      1, 1, 5.9425, 3.3225;
        'SWChinaCVM_1_0_025_sea',  2, 1, 5.302,  3.029;
        'SWChinaCVM_1_0_025_sea',  3, 1, 6.261,  3.105;
        'SWChinaCVM_1_0_025_sea',  4, 4, 6.751,  3.978;
        'Li2026_Vs',               1, 3, NaN,    3.4711;
        'CSES_VM1_0',              1, 5, NaN,    NaN;
        'CSES_VM1_0',              1, 6, NaN,    NaN;
        'CSES_VM1_0',              5, 1, NaN,    NaN;
        'LMS_Vp',                  2, 1, NaN,    NaN;
    };
    tol = 1e-8;
    for i = 1:size(cases, 1)
        id = cases{i, 1};
        iz = cases{i, 2};
        ip = cases{i, 3};
        m = r.models.(id);
        actual = [m.Vp_km_s(iz, ip), m.Vs_km_s(iz, ip)];
        expected = [cases{i, 4:5}];
        ok = abs(actual - expected) < tol | (isnan(actual) & isnan(expected));
        assert(all(ok), 'Longmenshan:PointTest', ...
            '%s 自检失败，坐标 [%.4f %.4f]，深度 %.4f km。预期 %s，实际 %s。', ...
            id, xy(ip, 1), xy(ip, 2), z(iz), mat2str(expected), mat2str(actual));
    end

    % 剖面中点落在 8 个相邻节点的中心，同时检查单深度输出与距离。
    s = catalog_query('section', [103.5 31; 103.75 31.25], 9, data_dir, 'CSES_VM1_0');
    m = s.models.CSES_VM1_0;
    assert(isequal(size(m.Vp_km_s), [1, 101]) && all(diff(s.distance_km) > 0) && ...
        abs(m.Vp_km_s(51) - 6.007875) < tol && abs(m.Vs_km_s(51) - 3.48925) < tol, ...
        'Longmenshan:SectionTest', '剖面中点速度、尺寸或距离自检失败。');

    % 非方形网格和倒序深度可检出维度对调和深度顺序错误。
    g = catalog_query('grid', {[103.5 103.75 104], [31 31.25]}, [10 8], data_dir, 'CSES_VM1_0');
    m = g.models.CSES_VM1_0;
    assert(isequal(size(m.Vp_km_s), [2, 2, 3]) && ...
        abs(m.Vp_km_s(1, 2, 3) - 5.890) < tol && abs(m.Vs_km_s(2, 1, 2) - 3.302) < tol, ...
        'Longmenshan:GridTest', '网格尺寸或深度、纬度、经度顺序自检失败。');
    report_files = run_filetest();
    report = struct('file_checks',report_files, 'passed', true, 'model_count', size(sources, 1), 'point_checks', size(cases, 1));
    fprintf('自检通过。已检查 %d 个模型版本、%d 组点值、1 条剖面和 1 个三维网格。\n', ...
        report.model_count, report.point_checks);
end

function report = run_filetest()
    % 使用可手算的非方形样例，独立于项目目录。测试只写入新建临时目录。
    folder = tempname;
    mkdir(folder);
    cleanup = onCleanup(@() rmdir(folder, 's'));
    read = @extract_longmenshan_velocity;
    profile = fullfile(folder, '二维 剖面.csv');
    write_sample(profile, sprintf('x,z,Vp\n2,5,6.4\n1,0,5\n2,0,5.2\n1,5,6\n'));
    p = read(['"' profile '"']);
    assert(p.dimension == 2 && isequal(p.Vp_km_s, [5 5.2; 6 6.4]) && ...
           isequal(p.axis_order, {'depth_km','x'}) && all(isnan(p.Vs_km_s(:))));
    matrix = fullfile(folder, 'velocity.txt');
    write_sample(matrix, sprintf('1800 2100 2400\n2500 2800 3200\n'));
    p = read(matrix);
    assert(p.dimension == 2 && isequal(p.velocity, [1800 2100 2400; 2500 2800 3200]));
    write_sample(matrix, sprintf('x z velocity\n1 0 5.1\n2 0 5.2\n1 5 6.1\n2 5 6.2\n'));
    p = read(matrix);
    assert(p.dimension == 2 && isequal(p.velocity, [5.1 5.2; 6.1 6.2]));
    map = fullfile(folder, 'map.dat');
    write_sample(map, sprintf('lon lat dep Vs\n101 31 5 3.1\n102 31 5 3.2\n101 32 5 3.3\n102 32 5 3.4\n'));
    p = read(map);
    assert(p.dimension == 2 && p.depth_km == 5 && isequal(p.Vs_km_s, [3.1 3.2; 3.3 3.4]));
    line = fullfile(folder, 'line.txt');
    write_sample(line, sprintf('lon lat dep Vp\n101 31 0 5\n102 32 0 6\n101 31 5 7\n102 32 5 8\n'));
    p = read(line);
    assert(p.dimension == 2 && isequal(p.Vp_km_s, [5 6; 7 8]) && isequal(p.latitude_deg, [31;32]));

    % 模拟 CSES，网格顺序为纬度、经度、深度，速度块中深度变化最快。
    cube = fullfile(folder, 'renamed.txt');
    write_sample(cube, sprintf('2 3 2\n30 32\n100 101 102\n0 10\n1 2 3 4 5 6 7 8 9 10 11 12\n11 12 13 14 15 16 17 18 19 20 21 22\n'));
    v = read(cube, 'all');
    assert(v.source_dimension == 3 && isequal(size(v.Vp_km_s), [2 2 3]) && v.Vs_km_s(2,2,3) == 22);
    a = read(cube, 'slice', 'depth', 0);
    b = read(cube, 'slice', 'lat', 32);
    c = read(cube, 'slice', 'lon', 101);
    d = read(cube, 'slice', 'depth', 5);
    assert(a.dimension == 2 && isequal(a.Vp_km_s, [1 3 5; 7 9 11]));
    assert(isequal(b.Vp_km_s, [7 9 11; 8 10 12]) && isequal(c.Vp_km_s, [3 9; 4 10]));
    assert(isequal(d.Vp_km_s, a.Vp_km_s+0.5) && isequal(d.Vs_km_s, a.Vs_km_s+0.5));
    % 检查单波文件的变量、坐标、缺测掩膜、文件配对及重复运行。
    assert(isfile(v.saved_files.Vp) && isfile(v.saved_files.Vs));
    P = load(d.saved_files.Vp);
    S = load(d.saved_files.Vs);
    assert(isfield(P,'Vp') && ~isfield(P,'Vs') && ~isfield(P.R,'Vs_km_s'));
    assert(isfield(S,'Vs') && ~isfield(S,'Vp') && ~isfield(S.R,'Vp_km_s'));
    assert(isequaln(P.Vp,d.Vp_km_s) && isequaln(P.R.Vp_km_s,P.Vp));
    assert(isequaln(S.Vs,d.Vs_km_s) && isequaln(S.R.Vs_km_s,S.Vs));
    assert(isequal(P.R.velocity_fields,{'Vp_km_s'}) && isequal(S.R.velocity_fields,{'Vs_km_s'}));
    assert(isequal(P.R.longitude_deg,d.longitude_deg) && isequal(S.R.latitude_deg,d.latitude_deg));
    assert(P.R.depth_km == 5 && S.R.depth_km == 5 && isequal(P.R.axis_order,S.R.axis_order));
    check = read(cube,'slice','depth',5);
    assert(endsWith(check.saved_files.Vp,'_02_Vp.mat') && endsWith(check.saved_files.Vs,'_02_Vs.mat'));
    assert(isfile(d.saved_files.Vp) && isfile(d.saved_files.Vs));
    one = read(profile,'all');
    two = read(map,'all');
    assert(isfield(one.saved_files,'Vp') && ~isfield(one.saved_files,'Vs'));
    assert(isfield(two.saved_files,'Vs') && ~isfield(two.saved_files,'Vp'));
    % 已有合并文件中的经纬度、缺测点均应保留，原始文件不得被改写。
    combined = fullfile(folder,'combined.mat');
    R = d;
    R.Vp_km_s(1,1) = NaN;
    Vp = R.Vp_km_s;
    Vs = R.Vs_km_s;
    save(combined,'R','Vp','Vs');
    target = fullfile(folder,'输出');
    split = read(combined,'OutputDir',target);
    P = load(split.saved_files.Vp);
    S = load(split.saved_files.Vs);
    assert(isequaln(P.Vp,Vp) && isequaln(S.Vs,Vs) && isequaln(P.R.latitude_deg,R.latitude_deg));
    assert(~isfield(P.R,'saved_files') && ~isfield(S.R,'saved_files'));
    assert(strcmp(split.saved_files.Vp,fullfile(target,'Vp','combined_Vp.mat')));
    reloaded = read(split.saved_files.Vp);
    assert(isequaln(reloaded.Vp_km_s,Vp) && strcmp(reloaded.saved_files.Vp,split.saved_files.Vp));
    restored = load(combined);
    assert(isequaln(restored.R,R) && isequaln(restored.Vp,Vp) && isequaln(restored.Vs,Vs));
    cut = read(v.saved_files.Vs,'slice','depth',5,'OutputDir',target);
    assert(isequaln(cut.Vs_km_s,d.Vs_km_s) && ~isfield(cut.saved_files,'Vp'));

    must_fail(@() read(cube,'slice','depth',11), 'Longmenshan:OutOfRange');
    must_fail(@() read(cube,'slice','bad',1), 'Longmenshan:InvalidAxis');
    must_fail(@() read(map,'slice','depth',5), 'Longmenshan:Not3D');

    modfile = fullfile(folder, '103.0_31.1.mod');
    write_sample(modfile, sprintf('5 3.267\n10 3.4711\n'));
    p = read(modfile);
    assert(p.dimension == 1 && p.longitude_deg == 103 && p.Vs_km_s(2) == 3.4711);
    matfile = fullfile(folder, 'a.mat');
    Vp = reshape(1:24, [2 3 4]);
    save(matfile, 'Vp');
    p = read(matfile,'slice',3,2);
    assert(isequal(p.Vp, Vp(:,:,2)) && isequal(p.axis_order, {'dim1','dim2'}));
    must_fail(@() read(matfile,'slice',2,1.5), 'Longmenshan:InvalidIndex');
    lat = [31 30 29];
    lon = [100 101 102 103];
    depth_km = [0 10];
    save(matfile, 'Vp', 'lat', 'lon', 'depth_km');
    p = read(matfile,'slice','lat',30.5);
    assert(isequal(p.Vp, reshape(mean(Vp(:,1:2,:),2),2,4)));
    velocity = [1 2 3; 4 5 6];
    save(matfile,'velocity');
    p = read(matfile);
    assert(p.source_dimension == 2 && isequal(p.velocity,velocity));
    copy = fullfile(folder, 'copy.txt');
    write_sample(copy, sprintf('#Lat/Lon/Depth/Vp/Avg-Vp/dVp\n31 103 5 6 7 0\n31 104 5 5 8 0\n31 103 10 7 8 0\n31 104 10 6 9 0\n'));
    p = read(copy);
    assert(p.dimension == 2 && isequal(p.Vp_km_s,[6 5;7 6]) && isequal(p.velocity_fields, {'Vp_km_s'}));
    bad = fullfile(folder, 'bad.txt');
    write_sample(bad, sprintf('101 31 0 0.70 0.65\n102 31 0 0.78 0.91\n'));
    must_fail(@() read(bad), 'Longmenshan:AmbiguousTable');
    write_sample(bad, sprintf('x z Vp\n0 0 6\n0 0 7\n'));
    must_fail(@() read(bad), 'Longmenshan:DuplicateNodes');
    write_sample(bad, sprintf('x z Vp\n1 0 5\n2 0\n1 5 6 7\n'));
    must_fail(@() read(bad), 'Longmenshan:ColumnCount');
    % 以下检查窗口与命令行共用的逻辑，依旧只使用临时目录。
    manual = fullfile(folder,'manual.csv');
    write_sample(manual,sprintf('6000,1000,5000,9\n5000,1000,0,9\n6400,2000,5000,9\n5200,2000,0,9\n'));
    raw = read_source(manual,'Vp(m/s) x(m) z[m] skip');
    p = full_result(raw,manual);
    assert(isequal(p.axis_order,{'depth_km','x_km'}) && isequal(p.depth_km,[0;5]) && ...
        isequal(p.x_km,[1;2]) && max(abs(p.Vp_km_s-[5 5.2;6 6.4]),[],'all')<1e-10);
    assert(isscalar(selection_items(p)));
    write_sample(manual,sprintf('lat,lon,depth_m,Vs_m_s\n30,100,5000,3200\n31,100,5000,3300\n'));
    p = full_result(read_source(manual),manual);
    assert(p.dimension==1 && p.depth_km==5 && abs(p.Vs_km_s(1)-3.2)<1e-12);
    must_fail(@() read_source(manual,'lat(m) lon z Vs'),'Longmenshan:Units');
    plain = read(matrix,'all');
    assert(isfield(plain.saved_files,'velocity') && ~isfield(plain.saved_files,'Vp'));
    plain2 = read(plain.saved_files.velocity);
    assert(isequal(plain2.velocity,plain.velocity) && isequal(plain2.axis_order,plain.axis_order));
    raw = read_source(cube);
    entire = full_result(raw,cube);
    shown = preview_plane(raw,entire,'Vp_km_s');
    assert(entire.dimension==3 && shown.dimension==2 && numel(selection_items(entire))==4);
    assert(isequal(shown.Vp_km_s,a.Vp_km_s) && isequal(size(entire.Vp_km_s),[2 2 3]));
    assert(contains(slice_note(raw,1,5),'插值') && contains(slice_note(raw,1,0),'原始网格'));
    [~,tag] = app_output(cube,d);
    assert(strcmp(tag,'renamed_5km'));
    % 顶层三维数组为 x、z、y 顺序，轴也可下降排列。拆分并重读后仍按原轴切片。
    x_m = [0 1000 2000 3000];
    y_m = [2000 1000 0];
    z_m = [0 10000];
    Vp_m_s = reshape(5000+(1:24),[4 2 3]);
    save(matfile,'Vp_m_s','x_m','z_m','y_m');
    p = read(matfile,'all');
    assert(isequal(p.axis_order,{'x_km','z_km','y_km'}));
    cut = read(p.saved_files.Vp,'slice','z',5,'OutputDir',target);
    expected = reshape(mean(Vp_m_s,2),[4 3])/1000;
    assert(isequal(cut.axis_order,{'x_km','y_km'}) && max(abs(cut.Vp_km_s-expected),[],'all')<1e-12);
    [xx,yy,displayed] = display_grid(cut,cut.Vp_km_s);
    assert(isequal(xx,[0;1;2;3]) && isequal(yy,[0;1;2]) && isequal(displayed,flipud(cut.Vp_km_s.')));
    z_m = [0 0];
    save(matfile,'Vp_m_s','x_m','z_m','y_m');
    must_fail(@() read(matfile,'all'),'Longmenshan:BadMatAxis');
    V = nan(2,3,4);
    V(1,2,4) = 4600;
    save(matfile,'V');
    raw = read_source(matfile);
    p = full_result(raw,matfile);
    shown = preview_plane(raw,p,'V');
    assert(shown.slice_value==4 && shown.V(1,2)==4600 && nnz(isfinite(shown.V))==1);
    must_fail(@() extract_native(raw,matfile,'slice',3,2),'Longmenshan:NoData');

    model = [5100 5300 5500;6150 6250 6350];
    distance0 = [0 1500 3500];
    depth0 = [0 2000];
    save(matfile,'model','distance0','depth0');
    must_fail(@() read_source(matfile),'Longmenshan:NoVelocity');
    raw = read_source(matfile,'Vp_m_s=model x_m=distance0 depth_m=depth0');
    p = full_result(raw,matfile);
    assert(isequal(p.axis_order,{'depth_km','x_km'}) && p.Vp_km_s(2,2)==6.25 && p.x_km(3)==3.5);
    must_fail(@() read_source(matfile,'Vp=missing'),'Longmenshan:MatMapping');
    must_fail(@() read_source(matfile,'Vp=model Vs=model'),'Longmenshan:MatMapping');
    report = struct('passed',true);
    fprintf('文件提取自检通过，已核对二维直读、三维全量、切片、插值、分波读写、单位、变量对应关系与异常输入。\n');
end

function write_sample(path, content)
    f = fopen(path, 'wt');
    assert(f >= 0, '无法创建测试样例。');
    cleanup = onCleanup(@() fclose(f));
    fprintf(f, '%s', content);
end

function must_fail(f, expected)
    try
        f();
    catch err
        if strcmp(err.identifier, expected)
            return;
        end
        rethrow(err);
    end
    error('Longmenshan:MissingError', '未检出异常 %s。', expected);
end

function report = run_uitest()
    % 在有桌面的 MATLAB 中走一遍真实按钮回调。样例和输出只写临时目录。
    folder = tempname;
    mkdir(folder);
    tmp = onCleanup(@() rmdir(folder,'s'));
    path = fullfile(folder,'示例.csv');
    write_sample(path,sprintf(['lon,lat,depth,Vp,Vs\n' ...
        '101,30,0,5,3\n101,31,0,6,3\n102,30,0,7,4\n102,31,0,8,4\n' ...
        '101,30,10,7,4\n101,31,10,8,4\n102,30,10,9,5\n102,31,10,10,5\n']));
    fig = velocity_window();
    win = onCleanup(@() delete(fig));
    control = @(tag) findall(fig,'Tag',tag);
    pathBox = control('ModelPath');
    loadButton = control('ReadModel');
    mode = control('ExtractionMode');
    pos = control('SliceValue');
    wave = control('PreviewWave');
    png = control('ExportPNG');
    saveButton = control('SaveMAT');
    pathBox.Value = path;
    feval(loadButton.ButtonPushedFcn,loadButton,[]);
    assert(numel(mode.Items)==4 && strcmp(saveButton.Enable,'on') && strcmp(png.Enable,'on'));
    assert(~isfolder(fullfile(folder,'Vp')) && ~isfolder(fullfile(folder,'Vs')));
    mode.Value = mode.Items{2};
    feval(mode.ValueChangedFcn,mode,[]);
    pos.Value = '1000';
    feval(pos.ValueChangedFcn,pos,[]);
    assert(strcmp(saveButton.Enable,'off') && strcmp(png.Enable,'off'));
    pos.Value = '5';
    feval(pos.ValueChangedFcn,pos,[]);
    wave.Value = 'Vs';
    feval(wave.ValueChangedFcn,wave,[]);
    assert(strcmp(png.Enable,'on'));
    drawnow;
    feval(png.ButtonPushedFcn,png,[]);
    assert(isfile(fullfile(folder,'figures','示例_5km_Vs.png')));
    feval(saveButton.ButtonPushedFcn,saveButton,[]);
    P = load(fullfile(folder,'Vp','示例_5km_Vp.mat'));
    S = load(fullfile(folder,'Vs','示例_5km_Vs.mat'));
    assert(isequal(P.Vp,[6 8;7 9]) && isequal(S.Vs,[3.5 4.5;3.5 4.5]));
    assert(~isfield(P,'Vs') && ~isfield(S,'Vp') && P.R.depth_km==5 && S.R.depth_km==5);
    report = struct('passed',true);
    fprintf('窗口自检通过。已检查三维预览、越界保护、插值、波型切换、成图与分波保存。\n');
end

% ============================ 图形界面 ============================
function fig = velocity_window()
    screen = get(groot,'ScreenSize');
    w = min(1150,max(900,screen(3)-100));
    h = min(770,max(630,screen(4)-105));
    fig = uifigure('Name','速度模型提取与成图','Visible','off', ...
        'Position',[max(1,(screen(3)-w)/2) max(1,(screen(4)-h)/2) w h], ...
        'Color',[.94 .96 .97],'Tag','VelocityWindow');
    try
        c = make_controls(fig);
        data = [];
        origin = [];
        output = [];
        plane = [];
        source = '';
        layout = '';
        selection = [];
        c.pick.ButtonPushedFcn = @pick_file;
        c.folder.ButtonPushedFcn = @pick_directory;
        c.read.ButtonPushedFcn = @read_model;
        c.path.ValueChangedFcn = @invalidate;
        c.columns.ValueChangedFcn = @invalidate;
        c.mode.ValueChangedFcn = @new_mode;
        c.position.ValueChangedFcn = @refresh;
        c.wave.ValueChangedFcn = @draw_preview;
        c.browse.ButtonPushedFcn = @pick_target;
        c.save.ButtonPushedFcn = @save_result;
        c.png.ButtonPushedFcn = @save_figure;
        c.help.ButtonPushedFcn = @(~,~) show_help(fig);
        invalidate();
        fig.Visible = 'on';
    catch err
        delete(fig);
        rethrow(err);
    end

    function status(msg)
        c.status.Text = msg;
        c.status.Tooltip = msg;
    end

    function clear_plot(msg)
        plane = [];
        c.png.Enable = 'off';
        c.stats.Text = '';
        c.stats.Tooltip = '';
        colorbar(c.axes,'off');
        cla(c.axes,'reset');
        axis(c.axes,'off');
        text(c.axes,.5,.5,msg,'Units','normalized','HorizontalAlignment','center', ...
            'FontName',c.font,'FontSize',13,'Color',[.32 .43 .5],'Interpreter','none');
    end

    function invalidate(~,~)
        source = '';
        data = [];
        origin = [];
        output = [];
        selection = [];
        c.save.Enable = 'off';
        c.mode.Items = {'读取后自动判断维度'};
        c.mode.Enable = 'off';
        c.wave.Items = {'波型'};
        c.wave.Enable = 'off';
        c.position.Value = '';
        c.position.Enable = 'off';
        c.coord.Text = '坐标值';
        c.model.Text = '未载入模型';
        c.format.Tooltip = '';
        c.summary.Tooltip = '';
        c.format.Text = '支持模型文本、MAT 及 MOD';
        c.reference.Text = '坐标范围从输入数据中读取';
        for j = 1:3
            c.ranges(j).Text = '';
            c.ranges(j).Tooltip = '';
        end
        c.summary.Text = '';
        c.hint.Text = '常规文件无需填写列序或变量。';
        clear_plot('选取模型后，在这里预览速度分布');
        status('选取文件会自动读取。手动粘贴路径或更改列序后，请点击“读取”。');
    end

    function pick_file(~,~)
        [file,folder] = uigetfile({'*.txt;*.dat;*.csv;*.tsv;*.asc;*.xyz;*.sea_level;*.mat;*.mod','速度模型'; ...
            '*.mat','MAT 文件';'*.mod','单点横波模型';'*.*','全部文件'},'选择速度模型');
        if isequal(file,0)
            return;
        end
        c.path.Value = fullfile(folder,file);
        c.columns.Value = '';
        read_model();
    end

    function pick_directory(~,~)
        path = uigetdir(pwd,'选择包含 经度_纬度.mod 文件的目录');
        if ~isequal(path,0)
            c.path.Value = path;
            c.columns.Value = '';
            read_model();
        end
    end

    function read_model(~,~)
        invalidate();
        dlg = uiprogressdlg(fig,'Title','读取模型','Message','正在识别格式并检查坐标…','Indeterminate','on');
        done = onCleanup(@() close(dlg));
        try
            path = locate_model(c.path.Value);
            schema = strtrim(c.columns.Value);
            raw = read_source(path,schema);
            r = full_result(raw,path);
            if ~isempty(schema)
                r.input_layout = schema;
            end
            data = raw;
            origin = r;
            source = path;
            layout = schema;
            c.path.Value = path;
            c.target.Value = app_output(path,r);
            show_model(c,r);
            items = selection_items(r);
            c.mode.Items = items;
            c.mode.Value = items{1};
            if r.dimension==3
                c.mode.Enable = 'on';
            end
            new_mode();
        catch err
            invalidate();
            status('未载入数据。请检查路径、格式和列序或变量，修正后点击“读取”。');
            clear done;
            uialert(fig,err.message,'读取失败','Interpreter','none');
        end
    end

    function new_mode(~,~)
        if isempty(origin)
            return;
        end
        k = find(strcmp(c.mode.Items,c.mode.Value),1)-1;
        if k==0
            c.position.Enable = 'off';
            c.position.Value = '';
            c.coord.Text = '坐标值';
        else
            [~,caption] = axis_caption(data.labels{k});
            c.coord.Text = caption;
            c.position.Enable = 'on';
            c.position.Value = sprintf('%.15g',central_coord(data,k));
        end
        refresh();
    end

    function refresh(~,~)
        % 选择无效时立即清空旧结果，避免误存上一次的速度层。
        if isempty(origin)
            return;
        end
        output = [];
        selection = [];
        c.save.Enable = 'off';
        c.wave.Enable = 'off';
        c.summary.Text = '';
        clear_plot('正在提取…');
        try
            k = find(strcmp(c.mode.Items,c.mode.Value),1)-1;
            if k==0
                r = origin;
                if r.dimension==3
                    c.hint.Text = '右图只预览一个层位。保存 MAT 时包含完整三维数据。';
                else
                    c.hint.Text = '已直接提取原始数据，无需选择切片。';
                end
            else
                value = str2double(c.position.Value);
                r = extract_native(data,source,'slice',k,value);
                if ~isempty(layout)
                    r.input_layout = layout;
                end
                c.hint.Text = slice_note(data,k,value);
            end
            waves = cellfun(@wave_kind,r.velocity_fields,'UniformOutput',false);
            previous = c.wave.Value;
            c.wave.Items = waves;
            c.wave.Value = waves{1};
            if any(strcmp(previous,waves))
                c.wave.Value = previous;
            end
            if numel(waves)>1
                c.wave.Enable = 'on';
            end
            c.summary.Text = sprintf('待保存   %s    ·    %s',result_size(r),strjoin(waves,' + '));
            c.summary.Tooltip = c.summary.Text;
            output = r;
            selection = {c.mode.Value,c.position.Value};
            c.save.Enable = 'on';
            draw_preview();
        catch err
            output = [];
            c.save.Enable = 'off';
            clear_plot('当前选择没有可用的提取结果');
            c.hint.Text = err.message;
            status(err.message);
        end
    end

    function draw_preview(~,~)
        if isempty(output)
            return;
        end
        clear_plot('正在更新预览…');
        try
            i = find(strcmp(c.wave.Items,c.wave.Value),1);
            key = output.velocity_fields{i};
            r = preview_plane(data,output,key);
            c.stats.Text = plot_velocity(c.axes,r,key,c.font);
            c.stats.Tooltip = c.stats.Text;
            plane = r;
            c.png.Enable = 'on';
            if isfield(data,'inferred_columns')
                status(['无表头，按 ' data.inferred_columns ' 读取。列顺序不符时请填写“列序或变量”并重新读取。']);
            elseif output.dimension==3
                status('预览为一个二维切面。需要单独保存切片时，请在左侧更改提取方式。');
            else
                status('预览切换只影响图片。保存 MAT 会按波型分别写入所有有效数据，同名文件自动编号。');
            end
        catch err
            clear_plot('未能绘制预览，可保存已提取的数据');
            status(['绘图失败  ' err.message]);
        end
    end

    function pick_target(~,~)
        initial = clean_path(c.target.Value);
        if ~isfolder(initial)
            initial = pwd;
        end
        folder = uigetdir(initial,'选择保存位置');
        if ~isequal(folder,0)
            c.target.Value = folder;
        end
    end

    function folder = checked_target()
        if isempty(output) || ~strcmp(source,clean_path(c.path.Value)) || ...
                ~strcmp(layout,strtrim(c.columns.Value)) || ~isequal(selection,{c.mode.Value,c.position.Value})
            error('Longmenshan:ChangedInput','输入已变化。请重新读取或确认坐标，检查预览后再保存。');
        end
        folder = clean_path(c.target.Value);
        if isempty(folder) || isfile(folder)
            error('Longmenshan:OutputDirectory','请选择有效的输出文件夹。');
        end
        folder = absolute_path(folder);
    end

    function save_result(~,~)
        dlg = uiprogressdlg(fig,'Title','保存 MAT','Message','正在按波型写入文件…','Indeterminate','on');
        done = onCleanup(@() close(dlg));
        try
            folder = checked_target();
            [~,stem] = app_output(source,output);
            files = save_wave_files(output,folder,stem);
            paths = struct2cell(files);
            if isempty(paths)
                error('Longmenshan:NoData','没有可保存的有效速度。');
            end
            status(sprintf('已保存 %d 个 MAT 文件    %s',numel(paths),folder));
            clear done;
            uialert(fig,strjoin(paths,sprintf('\n\n')),'保存完成','Icon','success','Interpreter','none');
        catch err
            clear done;
            status(err.message);
            uialert(fig,err.message,'保存失败','Interpreter','none');
        end
    end

    function save_figure(~,~)
        try
            folder = fullfile(checked_target(),'figures');
            if isempty(plane)
                error('Longmenshan:NoPreview','请先生成有效预览。');
            end
            if ~isfolder(folder)
                [ok,msg] = mkdir(folder);
                if ~ok
                    error('Longmenshan:OutputDirectory','无法创建成图目录。%s',msg);
                end
            end
            [~,stem] = app_output(source,plane);
            base = fullfile(folder,[stem '_' c.wave.Value]);
            file = [base '.png'];
            n = 1;
            while isfile(file) || isfolder(file)
                n = n+1;
                file = sprintf('%s_%02d.png',base,n);
            end
            exportgraphics(c.axes,file,'Resolution',300,'BackgroundColor','white');
            status(['图片已保存    ' file]);
            fprintf('图片已保存到 %s\n',file);
        catch err
            status(err.message);
            uialert(fig,err.message,'导出失败','Interpreter','none');
        end
    end
end

function c = make_controls(fig)
    % 图形布局。颜色、字体、界面宽度都集中在这里。
    font = velocity_font();
    c.font = font;
    navy = [19 46 67]/255;
    ink = [36 61 79]/255;
    teal = [0 111 107]/255;
    muted = [73 96 112]/255;
    white = [1 1 1];
    pale = [.94 .96 .97];
    root = uigridlayout(fig,[5 1],'RowHeight',{50,36,'1x',38,22}, ...
        'Padding',[14 10 14 12],'RowSpacing',10,'BackgroundColor',pale);

    head = ui_grid(root,1,1,{32},{'1x',112},navy,[16 9 12 9]);
    lbl = ui_text(head,1,1,'速度模型提取与成图',font,white,19);
    lbl.FontWeight = 'bold';
    c.help = ui_button(head,1,2,'格式说明',font,[.16 .33 .43],white);
    files = ui_grid(root,2,1,{36},{'1x',104,115,82},pale,[0 0 0 0]);
    c.path = ui_field(files,1,1,'粘贴模型路径，或从右侧选择文件',font);
    c.path.Tag = 'ModelPath';
    c.pick = ui_button(files,1,2,'选择文件',font,white,ink);
    c.folder = ui_button(files,1,3,'MOD 文件夹',font,white,ink);
    c.read = ui_button(files,1,4,'读取',font,teal,white);
    c.read.Tag = 'ReadModel';

    body = ui_grid(root,3,1,{'1x'},{336,'1x'},pale,[0 0 0 0]);
    side = ui_grid(body,1,1,{26,26,22,22,22,22,32,29,34,33,48,31}, ...
        {102,'1x'},white,[14 12 14 14]);
    side.Scrollable = 'on';
    c.model = ui_text(side,1,[1 2],'模型信息',font,navy,16);
    c.model.FontWeight = 'bold';
    c.format = ui_text(side,2,[1 2],'',font,ink,13);
    c.reference = ui_text(side,3,[1 2],'',font,muted,13);
    c.ranges = gobjects(1,3);
    for i = 1:3
        c.ranges(i) = ui_text(side,3+i,[1 2],'',font,ink,13);
    end
    ui_text(side,7,1,'列序或变量',font,muted,13);
    c.columns = ui_field(side,7,2,'自动识别，可填 x z Vp',font);
    c.columns.Tag = 'ColumnOrder';
    c.columns.Tooltip = '文本可填 lon lat depth Vp Vs，纯矩阵填 Vp、Vs 或 velocity。MAT 可填 Vp=vp0 Vs=vs0。填写后点击读取。';
    lbl = ui_text(side,8,[1 2],'提取方式',font,navy,16);
    lbl.FontWeight = 'bold';
    c.mode = uidropdown(side,'Items',{'读取后自动判断维度'},'FontName',font, ...
        'FontSize',14,'FontColor',ink,'BackgroundColor',white,'Tag','ExtractionMode');
    place(c.mode,9,[1 2]);
    c.coord = ui_text(side,10,1,'坐标值',font,ink,13);
    c.position = ui_field(side,10,2,'键入数值后按回车',font);
    c.position.Tag = 'SliceValue';
    c.hint = ui_text(side,11,[1 2],'',font,muted,13);
    c.hint.WordWrap = 'on';
    c.summary = ui_text(side,12,[1 2],'',font,teal,14);
    c.summary.FontWeight = 'bold';

    chart = ui_grid(body,1,2,{34,'1x',24},{'1x',112,110},white,[15 12 15 12]);
    lbl = ui_text(chart,1,1,'速度预览',font,navy,16);
    lbl.FontWeight = 'bold';
    c.wave = uidropdown(chart,'Items',{'波型'},'FontName',font,'FontSize',14, ...
        'FontColor',ink,'BackgroundColor',white,'Tag','PreviewWave');
    place(c.wave,1,2);
    c.wave.Tooltip = '选择预览和导出图片的波型，MAT 自动分开保存所有有效波型。';
    c.png = ui_button(chart,1,3,'导出 PNG',font,white,teal);
    c.png.Tag = 'ExportPNG';
    c.axes = uiaxes(chart,'Tag','VelocityAxes');
    place(c.axes,2,[1 3]);
    c.stats = ui_text(chart,3,[1 3],'',font,muted,13);
    c.stats.HorizontalAlignment = 'center';

    bottom = ui_grid(root,4,1,{38},{72,'1x',104,150},pale,[0 0 0 0]);
    ui_text(bottom,1,1,'保存位置',font,ink,14);
    c.target = ui_field(bottom,1,2,'默认保存在输入模型所在目录',font);
    c.target.Tag = 'OutputFolder';
    c.browse = ui_button(bottom,1,3,'更改目录',font,white,ink);
    c.save = ui_button(bottom,1,4,'分波保存 MAT',font,teal,white);
    c.save.Tag = 'SaveMAT';
    c.status = ui_text(root,5,1,'',font,muted,13);
end

function place(control,row,col)
    control.Layout.Row = row;
    control.Layout.Column = col;
end

function g = ui_grid(parent,row,col,heights,widths,bg,padding)
    g = uigridlayout(parent,[numel(heights) numel(widths)],'RowHeight',heights, ...
        'ColumnWidth',widths,'Padding',padding,'RowSpacing',6,'ColumnSpacing',9,'BackgroundColor',bg);
    place(g,row,col);
end

function l = ui_text(parent,row,col,txt,font,color,sz)
    l = uilabel(parent,'Text',txt,'FontName',font,'FontSize',sz,'FontColor',color,'Interpreter','none');
    place(l,row,col);
end

function e = ui_field(parent,row,col,hint,font)
    e = uieditfield(parent,'text','Placeholder',hint,'FontName',font,'FontSize',13, ...
        'BackgroundColor',[1 1 1],'FontColor',[.1 .2 .25]);
    place(e,row,col);
end

function b = ui_button(parent,row,col,txt,font,bg,fg)
    b = uibutton(parent,'push','Text',txt,'FontName',font,'FontSize',14,'FontWeight','bold', ...
        'BackgroundColor',bg,'FontColor',fg);
    place(b,row,col);
end

function font = velocity_font()
    fonts = listfonts;
    options = {'Noto Sans CJK SC','Microsoft YaHei','PingFang SC','Source Han Sans SC', ...
        'WenQuanYi Micro Hei','SimHei','SimSun','Noto Sans CJK JP'};
    font = get(groot,'DefaultAxesFontName');
    for i = 1:numel(options)
        if any(strcmpi(options{i},fonts))
            font = options{i};
            return;
        end
    end
end

function show_model(c,r)
    c.model.Text = sprintf('%d 维模型    %s',r.dimension,result_size(r));
    waves = cellfun(@wave_kind,r.velocity_fields,'UniformOutput',false);
    c.format.Text = sprintf('%s    ·    %s',char(r.format),strjoin(waves,' + '));
    c.format.Tooltip = c.format.Text;
    switch char(r.depth_reference)
        case 'sea_level'
            ref = '海平面，负值表示海平面以上';
        case 'ground_surface'
            ref = '当地地表';
        otherwise
            ref = '沿用源文件，未推断高程基准';
    end
    c.reference.Text = ['深度基准    ' ref];
    for i = 1:r.dimension
        name = r.axis_order{i};
        [~,label] = axis_caption(name);
        a = r.(name);
        c.ranges(i).Text = sprintf('%s     %.9g  ～  %.9g',label,min(a(:)),max(a(:)));
        c.ranges(i).Tooltip = sprintf('第 %d 维    %s    %d 个节点',i,name,size(r.(r.velocity_fields{1}),i));
    end
end

function show_help(fig)
    lines = {'文件选择后自动读取。也可粘贴路径，再点“读取”。', ...
        '支持 CSES、LMS、SWChinaCVM、TXT / DAT / CSV / TSV / ASC / XYZ、MAT 及 经度_纬度.mod。', ...
        '单个 MOD 为深度与 Vs 曲线。选择 MOD 文件夹可合并同一目录的多条曲线。', ...
        '', ...
        '文本列序平时留空。若列名缺失或不符，按从左到右的列序填写后重新读取。', ...
        '例如  lon lat depth Vp Vs   或   x(m) z(m) Vp(m/s) skip', ...
        '多余列填 skip，缺测值写 NaN。纯矩阵只填 Vp、Vs 或 velocity。', ...
        '经纬度用度。文本深度默认 km，Vp 和 Vs 默认 km/s。标明 m、m/s 时自动换算。', ...
        '', ...
        'MAT 可读本程序保存的 R，或顶层 Vp、Vs、Vp_km_s、Vs_km_s、Vp_m_s、Vs_m_s、V、vel、velocity。', ...
        '变量名不同时，可在“列序或变量”填 Vp=vp0 Vs=vs0，或填 Vp_m_s=model x_m=X z_m=Z。', ...
        '未标单位的 MAT 保留原单位。无坐标时按整数下标切片，同长度坐标默认按 z、y、x 顺序。', ...
        '', ...
        '二维数据直接提取。三维可选全量或指定切面。输入坐标后按回车，查看网格或插值提示。', ...
        'MAT 保存所有有效波型，分别写入 Vp、Vs 或 velocity 文件夹。PNG 只导出右侧所示图，保存在 figures 文件夹。'};
    uialert(fig,strjoin(lines,newline),'读取和保存说明','Icon','info','Interpreter','none');
end

% ========================== 窗口中的数据处理 ==========================
% 预览与保存分开。这里不调用会自动保存的命令行入口，也不重复读原文件。
function r = full_result(data,path)
    if isfield(data,'saved_result')
        r = data.saved_result;
    else
        r = extract_native(data,path,'all');
    end
end

function [kind,label] = axis_caption(name)
    switch lower(name)
        case {'depth_km','z_km'}
            kind = 'z'; label = '深度 (km)';
        case {'depth','dep','z'}
            kind = 'z'; label = '深度 (原单位)';
        case {'latitude_deg','latitude','lat'}
            kind = 'lat'; label = '纬度 (°)';
        case {'longitude_deg','longitude','lon'}
            kind = 'lon'; label = '经度 (°)';
        case {'x','y'}
            kind = lower(name); label = upper(name);
        case {'x_km','y_km'}
            kind = lower(name(1)); label = [upper(name(1)) ' (km)'];
        case {'distance_km','dist_km'}
            kind = 'x'; label = '距离 (km)';
        case {'distance','dist'}
            kind = 'x'; label = '距离 (原单位)';
        case 'station'
            kind = 'x'; label = '测点序号';
        otherwise
            kind = 'other'; label = name;
            if startsWith(name,'dim')
                kind = 'index';
                label = ['第 ' name(4:end) ' 维下标'];
            end
    end
end

function items = selection_items(r)
    if r.dimension==1
        items = {'一维曲线 · 直接提取'};
    elseif r.dimension==2
        items = {'二维模型 · 直接提取'};
    else
        items = {'完整三维数据','','',''};
        for k = 1:3
            [kind,label] = axis_caption(r.axis_order{k});
            switch kind
                case 'z'
                    items{k+1} = '水平切片 · 固定深度';
                case 'lat'
                    items{k+1} = '东西向剖面 · 固定纬度';
                case 'lon'
                    items{k+1} = '南北向剖面 · 固定经度';
                otherwise
                    items{k+1} = ['切片 · 固定' label];
            end
        end
    end
end

function coord = central_coord(data,k)
    a = data.coords{k};
    if isvector(a)
        coord = a(ceil(numel(a)/2));
    else
        % 起伏地表模型只取实际存在的公共深度，不平均层号。
        [z,~,id] = unique(a(:));
        common = z(accumarray(id,1)==numel(a)/size(a,1));
        if isempty(common)
            coord = median(a(:));
        else
            coord = common(ceil(numel(common)/2));
        end
    end
end

function plane = preview_plane(data,r,field)
    plane = r;
    if r.dimension~=3
        return;
    end
    kinds = cellfun(@axis_caption,r.axis_order,'UniformOutput',false);
    k = find(strcmp(kinds,'z'),1);
    if isempty(k)
        k = 3;
    end
    v = r.(field);
    a = data.coords{k};
    h = central_coord(data,k);
    % 中间层可能全部缺测。退回到所选波型实际有数据的层，仍保留完整三维结果。
    if isvector(a)
        used = any(isfinite(v),setdiff(1:3,k));
        nodes = a(used(:));
        [~,j] = min(abs(nodes(:)-h));
        h = nodes(j);
    else
        w = a(isfinite(v));
        [~,j] = min(abs(w-h));
        h = w(j);
    end
    plane = extract_native(data,r.source_file,'slice',k,h);
end

function txt = plane_caption(r)
    txt = '';
    if isfield(r,'slice_axis') && isfield(r,'slice_value')
        [kind,desc] = axis_caption(r.slice_axis);
        h = r.slice_value;
        if strcmp(kind,'z') && strcmp(r.slice_axis,'depth_km')
            if strcmp(r.depth_reference,'sea_level')
                if h==0
                    txt = '海平面 0 km';
                elseif h<0
                    txt = sprintf('海平面以上 %.8g km',-h);
                else
                    txt = sprintf('海平面以下 %.8g km',h);
                end
            elseif strcmp(r.depth_reference,'ground_surface')
                txt = sprintf('相对地表深度 %.8g km',h);
            else
                txt = sprintf('深度 %.8g km',h);
            end
        else
            txt = sprintf('%s = %.8g',desc,h);
        end
    elseif isfield(r,'depth_km') && isscalar(r.depth_km)
        txt = sprintf('深度 %.8g km',r.depth_km);
    elseif isfield(r,'latitude_deg') && isscalar(r.latitude_deg) && ...
            isfield(r,'longitude_deg') && isscalar(r.longitude_deg)
        txt = sprintf('经度 %.8g°  纬度 %.8g°',r.longitude_deg,r.latitude_deg);
    elseif isfield(r,'latitude_deg') && isscalar(r.latitude_deg)
        txt = sprintf('纬度 %.8g°',r.latitude_deg);
    elseif isfield(r,'longitude_deg') && isscalar(r.longitude_deg)
        txt = sprintf('经度 %.8g°',r.longitude_deg);
    end
end

function msg = slice_note(data,k,h)
    a = data.coords{k};
    if ~isvector(a)
        msg = '各测点地表起伏，按每列的实际深度取值。';
    elseif startsWith(data.labels{k},'dim')
        msg = sprintf('没有物理坐标，按 1 至 %d 的整数下标提取。',numel(a));
    elseif any(abs(a-h)<1e-9)
        msg = '命中原始网格，直接读取该层的速度。';
    elseif ~isvector(data.coords{1})
        msg = '位于两层之间，按公共深度层线性插值。';
    else
        msg = sprintf('在 %.8g 和 %.8g 之间线性插值，缺测处保留空白。', ...
            max(a(a<h)),min(a(a>h)));
    end
end

function textValue = result_size(r)
    sz = size(r.(r.velocity_fields{1}),1:r.dimension);
    textValue = strjoin(arrayfun(@num2str,sz,'UniformOutput',false),' × ');
end

function [folder,stem] = app_output(path,r)
    [folder,stem,ext] = source_parts(path);
    if strcmpi(ext,'.mat')
        stem = regexprep(stem,'_(Vp|Vs|velocity)$','','ignorecase');
        [above,last] = fileparts(folder);
        if any(strcmpi(last,{'Vp','Vs','velocity'})) && ~isempty(above)
            folder = above;
        end
    end
    if isfield(r,'mode') && strcmp(r.mode,'slice') && isfield(r,'slice_axis') && isfield(r,'slice_value')
        if ~strcmpi(ext,'.mat') || ~isfield(r,'source_file') || strcmp(r.source_file,path)
            stem = slice_stem(stem,r);
        end
    elseif ~strcmpi(ext,'.mat')
        stem = sprintf('%s_%dD',stem,r.dimension);
    end
end

% ============================== 预览与成图 ==============================
function stats = plot_velocity(ax,r,key,font)
    v = double(r.(key));
    valid = isfinite(v);
    if ~any(valid(:))
        error('Longmenshan:NoData','该波型在当前切面没有有效值。');
    end
    low = min(v(valid));
    high = max(v(valid));
    v(~valid) = NaN;
    colorbar(ax,'off');
    cla(ax,'reset');
    axis(ax,'on');
    ink = [.12 .24 .32];
    unit = '原单位';
    if endsWith(key,'_km_s','IgnoreCase',true) || ...
            (isfield(r,'velocity_unit') && strcmp(r.velocity_unit,'km/s'))
        unit = 'km/s';
    end
    switch wave_kind(key)
        case 'Vp'
            wave = 'P 波速度 Vp';
        case 'Vs'
            wave = 'S 波速度 Vs';
        otherwise
            wave = '速度';
    end
    name = [wave ' (' unit ')'];
    heading = strtrim([name '     ' plane_caption(r)]);
    if r.dimension==1
        coord = r.(r.axis_order{1});
        [kind,label] = axis_caption(r.axis_order{1});
        if strcmp(kind,'z')
            x = v(:); y = coord(:);
            xlab = name; ylab = label;
        else
            x = coord(:); y = v(:);
            xlab = label; ylab = name;
        end
        plot(ax,x,y,'-o','Color',[.02 .42 .45],'LineWidth',1.7,'MarkerSize',4, ...
            'MarkerFaceColor',[.02 .42 .45]);
        grid(ax,'on');
        ax.Color = [1 1 1];
        if strcmp(kind,'z')
            ax.YDir = 'reverse';
        end
        note = '';
    else
        [x,y,v,xlab,ylab,map,down] = display_grid(r,v);
        draw_cells(ax,x,y,v,low,high);
        ax.YDir = 'normal';
        if down
            ax.YDir = 'reverse';
        end
        if map
            % 经纬度比例按中纬度近似，东在右、北在上。
            daspect(ax,[1/max(cosd(mean(y)),.01) 1 1]);
        end
        cb = colorbar(ax,'eastoutside');
        cb.Color = ink;
        cb.FontName = font;
        cb.FontSize = 11;
        note = '';
        if any(~valid(:))
            note = '    ·    灰色为缺测';
        end
    end
    set(ax,'Box','on','Layer','top','TickDir','out','XColor',ink,'YColor',ink, ...
        'FontName',font,'FontSize',11,'LineWidth',.8,'TickLabelInterpreter','none');
    xlabel(ax,xlab,'FontName',font,'Color',ink,'Interpreter','none');
    ylabel(ax,ylab,'FontName',font,'Color',ink,'Interpreter','none');
    title(ax,heading,'FontName',font,'FontSize',14,'Color',ink,'FontWeight','bold','Interpreter','none');
    stats = sprintf('范围  %.6g ～ %.6g %s    ·    有效点  %d / %d%s', ...
        low,high,unit,nnz(valid),numel(v),note);
end

function [x,y,v,xlab,ylab,map,down] = display_grid(r,v)
    % 仅改变图上方向，绝不修改要保存的矩阵维序。
    first = r.axis_order{1};
    second = r.axis_order{2};
    [a,la] = axis_caption(first);
    [b,lb] = axis_caption(second);
    if strcmp(b,'z') || (any(strcmp(a,{'x','lon'})) && any(strcmp(b,{'y','lat'})))
        x = r.(first); y = r.(second);
        xlab = la; ylab = lb;
        horizontal = a; vertical = b;
        v = v.';
    else
        x = r.(second); y = r.(first);
        xlab = lb; ylab = la;
        horizontal = b; vertical = a;
    end
    map = strcmp(horizontal,'lon') && strcmp(vertical,'lat');
    down = any(strcmp(vertical,{'z','index'}));
    x = double(x(:));
    y = double(y);
    if isvector(y)
        y = y(:);
    end
    if size(v,2)~=numel(x) || size(v,1)~=size(y,1) || ~ismember(size(y,2),[1 numel(x)])
        error('Longmenshan:PreviewSize','坐标向量长度与速度矩阵不匹配，请检查 axis_order。');
    end
    if x(1)>x(end)
        x = flipud(x);
        v = fliplr(v);
        y = fliplr(y);
    end
    if isvector(y) && y(1)>y(end)
        y = flipud(y);
        v = flipud(v);
    end
end

function draw_cells(ax,x,y,v,low,high)
    % 等间距使用图像，非等距深度及地表起伏按每个节点的真实坐标绘制。
    regular = isvector(y) && uniform_spacing(x) && uniform_spacing(y);
    if regular
        imagesc(ax,x([1 end]),y([1 end]),v,'AlphaData',double(isfinite(v)), ...
            'AlphaDataMapping','none');
    else
        xe = cell_edges(x);
        ye = cell_edges(y);
        if isvector(ye)
            ye = repmat(ye,1,numel(xe));
        else
            ye = cell_edges(ye.').';
        end
        xe = repmat(xe.',size(ye,1),1);
        values = v([1:end end],[1:end end]);
        visible = isfinite(values);
        values(~visible) = low;
        surface(ax,xe,ye,zeros(size(ye)),values,'EdgeColor','none','FaceColor','flat', ...
            'AlphaData',double(visible),'AlphaDataMapping','none','FaceAlpha','flat');
        view(ax,2);
        ylim(ax,[min(ye(:)),max(ye(:))]);
        xlim(ax,[min(xe(:)),max(xe(:))]);
    end
    if high==low
        margin = max(1,abs(low))*.01;
        low = low-margin;
        high = high+margin;
    end
    set(ax,'Color',[.88 .91 .93],'CLim',[low high]);
    % 低速为红色，高速为蓝色。每种波型独立设置色标。
    rgb = [139 28 55; 201 56 53; 234 105 60; 249 161 89; 255 206 133; ...
        251 237 186; 218 237 221; 154 215 215; 84 175 201; 42 124 178; ...
        35 77 143; 28 43 93]/255;
    ramp = interp1(linspace(0,1,size(rgb,1)),rgb,linspace(0,1,256).','linear');
    colormap(ax,ramp);
end

function yes = uniform_spacing(v)
    d = diff(v);
    yes = all(abs(d-mean(d)) < 1e-9*max(1,max(abs(d))));
end

function e = cell_edges(v)
    e = [v(1,:); (v(1:end-1,:)+v(2:end,:))/2; v(end,:)];
end
