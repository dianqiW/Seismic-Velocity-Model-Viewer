function result = velocity_raw_ui_v2(source, varargin)
% VELOCITY_RAW_UI_V2  速度模型提取与成图 · 原始节点 V2（只取输入文件中已有的采样点）
%
%   便携版。将这一个 .m 文件复制到任意目录，在 MATLAB 桌面打开后点击运行。
%   建议使用 R2021b 或更新版本。模型数据另行选择，不依赖其他项目脚本。
%   velocity_raw_ui_v2                             % 打开图形界面
%   velocity_raw_ui_v2('ui', 'data')           % 打开界面并读取指定文件或 MOD 文件夹，不自动保存
%   velocity_raw_ui_v2('check')                    % 在临时目录检查读写、界面和 PNG
%   R = velocity_raw_ui_v2('model.csv','all','Columns','x z Vp','OutputDir','results')
%   同名文件先找当前文件夹，再找程序目录。可传相对路径或绝对路径。
%   R = velocity_raw_ui_v2('CSES_VM1.0.txt','slice','depth',4)
%   R = velocity_raw_ui_v2('LMS_vel(1).txt','slice','depth',5)
%   R = velocity_raw_ui_v2('SWChinaCVMv2.0.txt','all')
%   velocity_raw_ui_v2('filetest')                 % 临时样例，检查原值和分波保存
%   velocity_raw_ui_v2('uitest')                   % 在 MATLAB 桌面测试界面
%
% 1. 读数据。列名和单位只用于解释输入，不换单位，不删除零值、负值或缺测值。
% 2. 选坐标。三维模型可保存全部或选原始深度、纬度、经度。坐标不在文件中就停止。
% 3. 看图。一个色块对应一个实际网格点。一维只画采样点，不连线。
% 4. 保存。界面点击保存后才写文件。命令行提取自动保存，可在最后加 'OutputDir', 目录。
%    Vp、Vs 分开保存。R.axis_order 说明矩阵各维含义。R.node_present 如存在，
%    false 表示原表没有这个位置的记录，矩阵中该格留空，和源文件本身的 NaN 区分。
%
% 原始指本次输入的文件。已处理过的 MAT 不会自动还原。请优先选择原始发布文件。
% CSES_VM1.0 的 4 和 6 km 是相邻原始层，不能从这个文件直接取 5 km。

    if nargin>0 && ~(ischar(source) && isrow(source) || ...
            isstring(source) && isscalar(source) && ~ismissing(source))
        error('Velocity:Path','请传入单个文件名或目录。');
    end
    if nargin==0 || strcmpi(source,'ui')
        initialPath = '';
        if nargin>2
            error('Velocity:UI','界面模式只接受一个可选的模型路径。');
        elseif nargin==2
            p = varargin{1};
            if ~(ischar(p) && isrow(p) || isstring(p) && isscalar(p) && ~ismissing(p))
                error('Velocity:Path','请提供单个文件或文件夹路径。');
            end
            initialPath = clean_path(p);
        end
        fprintf('原始节点 V2    %s.m\n',mfilename('fullpath'));
        win = velocity_window(initialPath);
        if nargout>0
            result = win;
        end
        return;
    end
    if strcmpi(source,'check')
        fprintf('MATLAB %s  %s\n运行文件 %s\n',version,computer,mfilename('fullpath'));
        result.files = run_filetest();
        result.ui = run_uitest();
        fprintf('本机自检通过。测试只使用临时数据。\n');
        return;
    elseif strcmpi(source,'filetest')
        result = run_filetest();
        return;
    elseif strcmpi(source,'uitest')
        result = run_uitest();
        return;
    elseif strcmpi(source,'cli')
        source = input('输入模型文件或 MOD 文件夹路径 > ','s');
    end
    % 命令行与界面使用同一套列名和 MAT 变量对应关系。
    layout = '';
    outDir = '';
    while numel(varargin)>=2
        opt = varargin{end-1};
        if ~(ischar(opt) || (isstring(opt) && isscalar(opt))) || ...
                ~any(strcmpi(opt,{'Columns','OutputDir'}))
            break;
        end
        x = varargin{end};
        if ~(ischar(x) && isrow(x) || isstring(x) && isscalar(x) && ~ismissing(x))
            error('Velocity:Option','%s 应为一段文字。',char(opt));
        end
        if strcmpi(opt,'OutputDir')
            outDir = clean_path(x);
            if isempty(outDir)
                error('Velocity:Output','请指定有效的保存目录。');
            end
        else
            layout = strtrim(char(x));
        end
        varargin(end-1:end) = [];
    end
    source = locate_model(source);
    [parent,stem,ext] = source_parts(source);
    defaultOutput = isempty(outDir);
    if defaultOutput
        outDir = parent;
    end
    data = read_source(source,layout);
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
    if ~isempty(layout)
        result.input_layout = layout;
    end
    result.saved_files = save_wave_files(result,outDir,stem);
end

% ===================== 本机路径 =====================
function source = locate_model(source)
    source = clean_path(source);
    if isempty(source)
        error('Longmenshan:InvalidPath','请先选择文件或 MOD 文件夹。');
    end
    [candidate,relative] = absolute_path(source);
    if relative && ~isfile(candidate) && ~isfolder(candidate)
        % 例如将程序与 data 子目录一起复制到另一台电脑后，仍可用相对路径。
        candidate = fullfile(fileparts(mfilename('fullpath')),source);
    end
    if ~isfile(candidate) && ~isfolder(candidate)
        error('Longmenshan:MissingFile', ...
            '找不到 %s。请用“选择文件”或“MOD 文件夹”指定本机路径。',source);
    end
    source = candidate;
end

function path = clean_path(path)
    path = strtrim(char(path));
    if numel(path)>=2 && any(path(1)==[char(39),char(34)]) && path(end)==path(1)
        path = path(2:end-1);
    end
    if ispc
        path = strrep(path,'/','\');
    end
end

function [parent,stem,ext] = source_parts(source)
    [parent,stem,ext] = fileparts(source);
    if isfolder(source)
        parent = source;
        [~,name,suffix] = fileparts(regexprep(source,'[\\/]+$',''));
        stem = [name suffix];
        if isempty(stem), stem = 'model'; end
        ext = '';
    end
end

function [folder,relative] = absolute_path(folder)
    folder = clean_path(folder);
    if isempty(folder)
        error('Longmenshan:InvalidPath','路径不能为空。');
    end
    if strcmp(folder,'~') || startsWith(folder,['~' filesep])
        if ispc
            home = getenv('USERPROFILE');
        else
            home = getenv('HOME');
        end
        if isempty(home)
            error('Longmenshan:Home','未找到主目录，请直接选择完整路径。');
        end
        folder = fullfile(home,folder(3:end));
    end
    % 在 Windows 保留盘符和 UNC 共享路径。不同操作系统的盘符不可直接互换。
    drive = ~isempty(regexp(folder,'^[a-zA-Z]:[\\/]','once'));
    if ~ispc && (drive || startsWith(folder,'\\'))
        error('Longmenshan:OtherOS','这是 Windows 路径。请重新选择本机上的文件或目录。');
    end
    if ispc && ~isempty(regexp(folder,'^[a-zA-Z]:','once')) && ~drive
        error('Longmenshan:InvalidPath','盘符后应有路径分隔符。请使用完整路径。');
    end
    relative = ~startsWith(folder,filesep) && ~drive;
    if relative
        folder = fullfile(pwd,folder);
    end
end

function stem = slice_stem(stem, r)
    switch lower(r.slice_axis)
        case 'depth_km'
            stem = sprintf('%s_%.15gkm',stem,r.slice_value);
        case 'latitude_deg'
            stem = sprintf('%s_lat%.15g',stem,r.slice_value);
        case 'longitude_deg'
            stem = sprintf('%s_lon%.15g',stem,r.slice_value);
        otherwise
            stem = sprintf('%s_%s_%.15g',stem,r.slice_axis,r.slice_value);
    end
end

% ===================== Vp、Vs 分开写入新文件 =====================
function files = save_wave_files(r, folder, stem)
    % 内存中仍保留两种速度。写盘前先移除全部速度和旧路径，再只加入当前波型。
    stem = raw_name(stem);
    waves = {'Vp','Vs','velocity'};
    fields = fieldnames(r);
    keys = cellstr(lower(string(fields)));
    omit = ismember(keys,{'vp','vs','vp_km_s','vs_km_s','vp_m_s','vs_m_s','velocity','vel','v', ...
                          'saved_files','wave_type','velocity_unit','velocity_fields'});
    metadata = rmfield(r,fields(omit));
    selected = cell(size(waves));
    files = struct();
    for i = 1:numel(waves)
        % 文件里有该波型就保留，包括整层为 NaN 的情况。
        aliases = {[waves{i} '_km_s'],[waves{i} '_m_s'],waves{i}};
        if strcmp(waves{i},'velocity')
            aliases = {'velocity','vel','v'};
        end
        for j = 1:numel(aliases)
            id = find(strcmpi(fields,aliases{j}),1);
            if ~isempty(id)
                a = r.(fields{id});
                if isnumeric(a) && isreal(a) && ~isempty(a)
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
        key = field;
        R.velocity_unit = field_unit(field,r);
        R.extraction_method = 'input_nodes_only';
        R.velocity_fields = {key};
        R.(key) = r.(field);
        % 顶层 Vp 或 Vs 用于直接访问。单波型 R 供现有绘图程序读取。
        save_one_wave(files.(w),w,R);
        fprintf('%s 已保存到 %s\n',w,files.(w));
    end
end

function name = raw_name(stem)
    name = [regexprep(stem,'_raw$','') '_raw'];
end

function unit = field_unit(key,r)
    if endsWith(key,'_km_s','IgnoreCase',true)
        unit = 'km/s';
    elseif endsWith(key,'_m_s','IgnoreCase',true)
        unit = 'm/s';
    elseif isfield(r,'velocity_unit') && any(strcmp(r.velocity_unit,{'m/s','km/s'}))
        unit = char(r.velocity_unit);
    else
        unit = 'source_native';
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

% ===================== 识别格式，读取原始记录 =====================
function data = read_source(path, layout, progress)
    if nargin<3, progress = []; end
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
    if ~isempty(layout) && (isfolder(path) || strcmpi(ext,'.mod'))
        error('Longmenshan:Layout','读取 MOD 时请清空自定义列序和变量名。');
    end
    if isfolder(path) || strcmpi(ext, '.mod')
        [records,units] = read_mod(path,progress);
        m = make_volume(records, false);
        fmt = 'MOD (Vs)';
    elseif strcmpi(ext, '.mat')
        data = read_mat_model(path,layout);
        return;
    elseif any(strcmpi(ext, {'.zip','.rar','.7z','.gz'}))
        error('Longmenshan:Archive', '请先解压 ZIP 或 RAR，再选其中的速度表或直接含有 .mod 文件的目录。');
    elseif ~any(strcmpi(ext, {'','.txt','.dat','.csv','.tsv','.asc','.xyz','.sea_level'}))
        error('Longmenshan:UnsupportedType', '不支持扩展名 %s。请使用模型文本、MAT 或 .mod。', ext);
    elseif ~isempty(regexpi(leaf, 'resolution|prfCCP[-_]tomo|readme|moho', 'once'))
        error('Longmenshan:NotVelocity', '%s 是辅助资料，不能作为速度模型读取。', leaf);
    else
        [raw, header, cses, units] = read_text_model(path, kind, layout);
        % 小型纯矩阵与少列坐标表可能同形，仅把明确的矩阵名称作为补充依据。
        if ~cses && isempty(header) && isempty(kind) && ...
                any(strcmpi(base, {'vp','vs','velocity','vel','v'}))
            header = {lower(base)};
        end
        if cses
            m = decode_cses(raw);
            units = model_units(true);
            fmt = 'CSES (Vp, Vs)';
        elseif isscalar(header) || (isempty(header) && size(raw, 2) > 6)
            % 纯矩阵不重排，也不猜测未注明的波型或单位。
            field = 'velocity';
            if isequal(header, {'vp'})
                field = wave_field('Vp',units.Vp);
            elseif isequal(header, {'vs'})
                field = wave_field('Vs',units.Vs);
            elseif ~isempty(header) && ~any(strcmp(header{1}, {'v','vel','velocity'}))
                error('Longmenshan:UnknownHeader', '矩阵表头应为 Vp、Vs 或 velocity。');
            end
            values.(field) = raw;
            data = indexed_data(values, '数值矩阵');
            if strcmp(field,'velocity')
                data.velocity_unit = units.velocity;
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
    if strcmp(labels{1},'depth_km')
        data.labels{1} = units.depth;
    end
    if isfield(m,'present')
        data.present = m.present;
    end
    if strcmp(fmt,'velocity table')
        data.values = struct('velocity',m.vp);
        data.velocity_unit = units.velocity;
    else
        % 不用全 NaN 的假矩阵代替模型中没有的波型。
        if ~any(strcmp(fmt,{'Vs table','MOD (Vs)'}))
            data.values.(wave_field('Vp',units.Vp)) = m.vp;
        end
        if ~any(strcmp(fmt,{'Vp table','LMS (Vp)'}))
            data.values.(wave_field('Vs',units.Vs)) = m.vs;
        end
    end
    if ~isempty(track)
        data.track = track;
    end
end

function u = model_units(known)
    % 仅标注单位。对没有说明的自定义数据，图上显示“原单位”。
    u = struct('depth','depth','Vp','','Vs','','velocity','');
    if known
        u.depth = 'depth_km';
        u.Vp = 'km/s';
        u.Vs = 'km/s';
    end
end

function field = wave_field(wave,unit)
    field = wave;
    if strcmp(unit,'m/s')
        field = [wave '_m_s'];
    elseif strcmp(unit,'km/s')
        field = [wave '_km_s'];
    end
end

function [names,units] = parse_heading(line,kind)
    names = {};
    units = model_units(~isempty(kind));
    if isempty(line)
        return;
    end
    line = regexprep(lower(line), '^[#%\s]+|["'']', '');
    line = strrep(strrep(line,'（','('),'）',')');
    line = strrep(line,'，',',');
    line = strrep(strrep(strrep(line,'经度','lon'),'纬度','lat'),'深度','depth');
    line = regexprep(line,'纵波速度|p波速度','vp');
    line = regexprep(line,'横波速度|s波速度','vs');
    line = regexprep(line, '\s*[\[(]\s*(km|m)\s*/\s*s\s*[\])]', '_$1_s');
    line = regexprep(line, '\s*[\[(]\s*(km|m|deg)\s*[\])]', '_$1');
    line = regexprep(line, '\s*[\[(]\s*°\s*[\])]', '_deg');
    if ~isempty(regexp(line,'[\[(]','once'))
        error('Longmenshan:Units','无法识别括号内的单位。请检查表头或在“列序或变量”中指定列名与单位。');
    end
    names = regexp(strtrim(line), '[\s,;/]+', 'split');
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
        if speed
            wave = wave_kind(name);
            if endsWith(item,'_km_s')
                units.(wave) = 'km/s';
            elseif endsWith(item,'_m_s')
                units.(wave) = 'm/s';
            end
        elseif lengthAxis && (endsWith(item,'_km') || endsWith(item,'_m'))
            if horizontal
                name = item;
            elseif endsWith(item,'_km')
                units.depth = 'depth_km';
            else
                units.depth = 'depth_m';
            end
        end
        names{k} = name;
    end
end

function [raw, header, cses, units] = read_text_model(path, kind, layout)
    if nargin < 3
        layout = '';
    end

    % 按行检查列数，避免 fscanf 跨行补齐而将后续节点整体错位。
    txt = fileread(path);
    if ~isempty(txt) && txt(1)==char(65279)
        txt(1) = [];
    end
    if any(txt == char(0))
        error('Longmenshan:Binary', '文件含二进制内容，不能按数值表读取。');
    end
    % 表格只接受数字和列名。空字段不能让后面的列向左移动。
    txt = strrep(txt,'，',',');
    if contains(txt,'"')
        txt = regexprep(txt,'(?m)(^|[,;\t]) *"([^"\r\n,;\t]*)" *(?=[,;\t]|\r?$)','$1$2');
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
        if ~comment || any(contains(line,{'纵波速度','横波速度','波速度'})) || ...
                ~isempty(regexpi(line, '(?<![a-z])(vp|vs|velocity|vel|v)(?![a-z])', 'once'))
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
    [header,units] = parse_heading(heading,kind);
    lines = lines(first:end);
    lines = regexprep(lines, '\s*[#%].*$', '');
    lines(cellfun('isempty', lines)) = [];
    if any(~cellfun('isempty', regexp(lines, '^[,;]|[,;]\s*[,;]|[,;]$', 'once')))
        error('Longmenshan:MissingValue', '表格存在空字段，请用 NaN 明确标出缺测值。');
    end
    lines = regexprep(lines, '[,;]', ' ');
    % Fortran 科学计数法 1.2D+03 和 1.2E+03 表示同一个数。
    lines = regexprep(lines,'(?<=[0-9.])[dD](?=[+-]?\d)','E');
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
    ix = column_id(h, {'lon','longitude','x','distance','dist','x_km','distance_km','dist_km','x_m','distance_m','dist_m'});
    iy = column_id(h, {'lat','latitude','y','y_km','y_m'});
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
    if ~isempty(ix) && any(strcmp(h{ix}, {'x','distance','dist','x_km','distance_km','dist_km','x_m','distance_m','dist_m'}))
        labels{3} = h{ix};
    end
    if ~isempty(iy) && any(strcmp(h{iy},{'y','y_km','y_m'}))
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
            data.coords{k} = v(:);
        elseif k==1 && any(strcmp(labels{k},{'depth_km','depth_m','depth'})) && isnumeric(v) && isreal(v) && ...
                isequal(size(v),size(a)) && all(isfinite(v(:))) && all(diff(v,1,1)>0,'all') && ...
                (n==2 || isequal(labels(2:3),{'latitude_deg','longitude_deg'}))
            data.coords{k} = v; % 起伏地表的深度逐列变化
        else
            error('Longmenshan:BadMatAxis','坐标 %s 的尺寸或深度顺序有误。',labels{k});
        end
    end
    if isfield(r,'node_present')
        if ~islogical(r.node_present) || numel(r.node_present)~=numel(a)
            error('Longmenshan:BadMask','节点标记与速度矩阵不一致。');
        end
        data.present = reshape(r.node_present,size(a));
    end
    if n < 3
        r.axis_order = labels;
        r.velocity_fields = reshape(fields,1,[]);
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
        loaded = load(path,'-mat','R');
        r = loaded.R;
        if isstruct(r) && isscalar(r) && isfield(r,'axis_order') && isfield(r,'dimension')
            inR = fieldnames(r);
            fields = inR(ismember(cellstr(lower(string(inR))), ...
                     {'vp_km_s','vs_km_s','vp_m_s','vs_m_s','vp','vs','velocity','vel','v'}));
            if isempty(fields)
                % 有的 MAT 把坐标放在 R 里，把速度单独保存在顶层。
                top = ismember(cellstr(lower(string(names))), ...
                    {'vp_km_s','vs_km_s','vp_m_s','vs_m_s','vp','vs','velocity','vel','v'});
                if any(top)
                    fields = names(top);
                    payload = mat_fields(path,info(top),fields);
                    for j = 1:numel(fields)
                        r.(fields{j}) = payload.(fields{j});
                    end
                end
            end
            if ~isempty(fields)
                data = restore_result(r,fields);
                if isfield(data,'saved_result')
                    data.saved_result.input_file = path;
                    data.saved_result.extraction_method = 'input_nodes_only';
                end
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
        coords{k} = vec(:);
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

% ===================== 取全部数据或原始切片 =====================
function r = extract_native(data, path, varargin)
    fields = fieldnames(data.values);
    sz = size(data.values.(fields{1}), 1:numel(data.labels));
    active = sz > 1;
    dim = nnz(active);
    if dim == 0
        error('Longmenshan:NoModel', '只找到一个孤立节点，无法构成速度剖面或网格。');
    end
    r.source_file = path;
    r.input_file = path;
    r.extraction_method = 'input_nodes_only';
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
        else
            error('Longmenshan:SliceUsage', '切片调用格式为 (文件路径, ''slice'', 轴名, 坐标值)。');
        end
        r.mode = 'slice';
        r.slice_axis = data.labels{ax};
        data = slice_native(data,ax,value);
        r.slice_value = data.coords{ax};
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
    if isfield(data,'present')
        r.node_present = reshape(data.present,shape);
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
    for k = 1:numel(fields)
        % 只移除固定轴，数值、精度、缺测标记均保持原样。
        r.(fields{k}) = reshape(data.values.(fields{k}),shape);
    end
    r.velocity_fields = fields(:).';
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
            case {'depth_km','depth_m','depth','dep'}
                label = sprintf('深度 %s（水平切片）', data.labels{k});
            case {'latitude_deg','latitude','lat'}
                label = sprintf('纬度 %s（东西向剖面）', data.labels{k});
            case {'longitude_deg','longitude','lon'}
                label = sprintf('经度 %s（南北向剖面）', data.labels{k});
        end
        fprintf('  %d 固定 %s，范围 %.10g 到 %.10g\n', k, label, min(a(:)), max(a(:)));
        nodes = axis_nodes(data,k);
        if numel(nodes)<=60
            fprintf('    原始坐标 %s\n',mat2str(nodes(:).',12));
        end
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
        groups = {{'depth_km','depth_m','depth','dep','z','z_km','z_m'}, {'latitude_deg','latitude','lat','y','y_km','y_m'}, ...
                  {'longitude_deg','longitude','lon','x','x_km','x_m'}};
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

function nodes = axis_nodes(data,k)
    a = data.coords{k};
    if isvector(a)
        nodes = a(:);
    else
        % 地表起伏时，各列最浅点的实际深度可能不同。
        nodes = unique(a(:));
    end
end

function idx = check_position(data,ax,value)
    if ~isnumeric(value) || ~isscalar(value) || ~isreal(value) || ~isfinite(value)
        error('Longmenshan:InvalidPosition','请指定一个原始坐标值。');
    end
    nodes = axis_nodes(data,ax);
    if strcmp(class(nodes),class(value))
        idx = find(nodes==value,1);
    else
        idx = find(double(nodes)==double(value),1);
    end
    if isempty(idx)
        below = nodes(double(nodes)<double(value));
        above = nodes(double(nodes)>double(value));
        neighbors = [max(below(:)); min(above(:))];
        error('Longmenshan:NotANode', ...
            '文件中没有 %s = %.15g。相邻原始坐标为 %s，请重新选择。', ...
            data.labels{ax},value,mat2str(neighbors(:).',15));
    end
end

function data = slice_native(data,ax,value)
    % 规则模型：直接取 V(i,:,:) 或 V(:,i,:) 或 V(:,:,i)。
    idx = check_position(data,ax,value);
    z = data.coords{1};
    if ax==1 && ~isvector(z)
        data = slice_by_depth(data,value);
        return;
    end
    pick = {':',':',':'};
    pick{ax} = idx;
    names = fieldnames(data.values);
    for k = 1:numel(names)
        V = data.values.(names{k});
        data.values.(names{k}) = V(pick{:});
    end
    if isfield(data,'present')
        data.present = data.present(pick{:});
    end
    if ~isvector(z)
        data.coords{1} = z(pick{:});
    end
    data.coords{ax} = data.coords{ax}(idx);
end

function data = slice_by_depth(data,value)
    % 起伏地表：逐列找真正等于指定深度的测点。没有记录的位置留空。
    z = data.coords{1};
    keep = (z==value);
    if isfield(data,'present')
        keep = keep & data.present;
    end
    if ~any(keep(:))
        error('Longmenshan:NotANode','没有这个深度的原始测点。');
    end
    sz = [1,size(z,2),size(z,3)];
    present = any(keep,1);
    names = fieldnames(data.values);
    for k = 1:numel(names)
        V = data.values.(names{k});
        if all(present(:))
            layer = reshape(V(keep),sz);
        else
            if ~isfloat(V)
                error('Longmenshan:MissingInteger','整数矩阵不能用 NaN 表示空位。请提取完整模型或选择完整深度层。');
            end
            layer = nan(sz,'like',V);
            % 每个位置最多命中一个深度，两侧按相同的经纬度次序取值。
            layer(present) = V(keep);
        end
        data.values.(names{k}) = layer;
    end
    data.present = present;
    data.coords{1} = z(find(keep,1));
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
    % 只检查坐标。包括 0、负值、Inf、NaN 在内的输入速度都原样保留。
end

function [raw,units] = read_mod(path,progress)
    if isfolder(path)
        files = dir(fullfile(path, '*'));
        files = files(~[files.isdir] & ~startsWith({files.name}, '.') & endsWith({files.name}, '.mod', 'IgnoreCase', true));
    else
        files = dir(path);
    end
    if isempty(files)
        error('Longmenshan:NoMOD', '该目录下没有 .mod 文件。压缩包请先解压，然后选直接含有 .mod 文件的目录。');
    end
    total = numel(files);
    records = cell(total,1);
    if ~isempty(progress)
        progress.Indeterminate = 'off';
        progress.Value = 0;
        progress.Message = sprintf('准备读取 %d 个 MOD 文件',total);
        drawnow limitrate;
    end
    for i = 1:total
        [~, stem] = fileparts(files(i).name);
        xy = str2double(strsplit(stem, '_', 'CollapseDelimiters', false));
        if numel(xy) ~= 2 || ~isreal(xy) || any(~isfinite(xy)) || any(abs(xy) > [180 90])
            error('Longmenshan:InvalidModName', '文件名应为 经度_纬度.mod，无法解析 %s。', files(i).name);
        end
        % 第三个输出是 CSES 格式的真假标记，第四个输出才是单位结构体。
        filename = fullfile(files(i).folder,files(i).name);
        try
            [profile,header,~,modelUnits] = read_text_model(filename,'mod');
        catch err
            error('Velocity:MODFile','读取 %s 失败。%s',files(i).name,err.message);
        end
        if ~isstruct(modelUnits) || ~all(isfield(modelUnits,{'depth','Vs'}))
            error('Velocity:MODUnits','未能正确读取 %s 的深度和速度单位。',files(i).name);
        end
        if i==1
            units = modelUnits;
        elseif ~isequal(units,modelUnits)
            error('Longmenshan:Units','同一目录的 MOD 单位不同，不能直接合在一起。');
        end
        if size(profile, 2) ~= 2 || (~isempty(header) && ~isequal(header, {'depth','vs'}))
            error('Longmenshan:InvalidMOD', '%s 应为深度、Vs 两列。', files(i).name);
        end
        records{i} = [repmat(xy(:).', size(profile,1), 1), profile(:,1), nan(size(profile,1),1), profile(:,2)];
        if ~isempty(progress) && (i==1 || mod(i,25)==0 || i==total)
            progress.Value = i/total;
            progress.Message = sprintf('已读取 %d / %d 个 MOD 文件',i,total);
            drawnow limitrate;
        end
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
    if numel(flat)<prod(sz)
        % 缺少整条记录时仅占位，不用其他节点的速度填补。
        model.present = false(sz);
        model.present(flat) = true;
    end
    model.vp(flat) = raw(:, 4);
    if size(raw, 2) == 5
        model.vs(flat) = raw(:, 5);
    end
end

% ==================== 临时样例测试 ====================
function report = run_filetest()
    folder = tempname;
    mkdir(folder);
    cleanup = onCleanup(@() rmdir(folder,'s'));

    % 只有 4、6 两层。5 既不能被算出来，也不能被换成其他层。
    src = fullfile(folder,'CSES_VM1.0.txt');
    write_sample(src,sprintf(['2 2 2\n30 31\n101 102\n4 6\n' ...
        '0 7 -9 8 6 9 NaN 10\n3 4 3.1 4.1 3.2 4.2 3.3 4.3\n']));
    D = read_source(src);
    R = full_result(D,src);
    assert(isequal(R.depth_km,[4;6]) && isequal(R.source_size,[2 2 2]));
    must_fail(@() extract_native(D,src,'slice','depth',5),'Longmenshan:NotANode');
    must_fail(@() extract_native(D,src,'slice','lat',30.5),'Longmenshan:NotANode');
    must_fail(@() extract_native(D,src,'slice','lon',101.9),'Longmenshan:NotANode');
    P = velocity_raw_ui_v2(src,'slice','depth',4,'OutputDir',folder);
    assert(isequaln(P.Vp_km_s,[0 -9;6 NaN]) && isequal(P.Vs_km_s,[3 3.1;3.2 3.3]));
    A = load(P.saved_files.Vp);
    B = load(P.saved_files.Vs);
    assert(isequaln(A.Vp,P.Vp_km_s) && isequaln(B.Vs,P.Vs_km_s));
    assert(~isfield(A,'Vs') && ~isfield(B,'Vp') && ~isfield(A.R,'Vs_km_s') && ~isfield(B.R,'Vp_km_s'));
    C = extract_native(D,src,'slice','lat',31);
    E = extract_native(D,src,'slice','lon',102);
    assert(isequaln(C.Vp_km_s,[6 NaN;9 10]) && isequaln(E.Vp_km_s,[-9 NaN;8 10]));

    % 混合单位、缺失位置和 NaN 均按输入保留。
    src = fullfile(folder,'samples.csv');
    write_sample(src,sprintf(['x(m),z(m),Vp(m/s),Vs(km/s)\n' ...
        '100,4000,5234,2.9\n100,6000,0,NaN\n200,6000,-1,3.1\n']));
    T = full_result(read_source(src),src);
    assert(isequal(T.depth_m,[4000;6000]) && isequal(T.x_m,[100;200]));
    assert(isequaln(T.Vp_m_s,[5234 NaN;0 -1]) && isequaln(T.Vs_km_s,[2.9 NaN;NaN 3.1]));
    assert(isequal(T.node_present,logical([1 0;1 1])));
    files = save_wave_files(T,folder,'samples');
    A = load(files.Vp);
    assert(isequaln(A.Vp,T.Vp_m_s) && strcmp(A.R.velocity_unit,'m/s'));
    B = full_result(read_source(files.Vs),files.Vs);
    assert(isequaln(B.Vs_km_s,T.Vs_km_s) && isequal(B.node_present,T.node_present));

    % 各个测点的表层深度不相同，只有一个点命中 -1。
    G = D;
    G.coords{1} = reshape([-1 4 -2 4 -3 4 -4 4],[2 2 2]);
    T = extract_native(G,'terrain','slice','depth',-1);
    assert(isequaln(T.Vp_km_s,[0 NaN;NaN NaN]) && nnz(T.node_present)==1);
    T = extract_native(G,'terrain','slice','depth',4);
    assert(isequal(T.Vp_km_s,[7 8;9 10]));
    T = extract_native(G,'terrain','slice','lon',102);
    assert(isequal(T.depth_km,[-3 -4;4 4]));
    must_fail(@() extract_native(G,'terrain','slice','depth',1),'Longmenshan:NotANode');

    % MAT 保留 single 类型、倒序深度和 m/s，零值、无穷大和缺测值也不替换。
    src = fullfile(folder,'test.mat');
    depth_m = [6000;4000];
    lat = (30:32).';
    lon = (101:104).';
    Vp_m_s = reshape(single(1:24),[2 3 4]);
    Vp_m_s(2,1,1) = Inf;
    Vp_m_s(2,2,1) = NaN;
    save(src,'Vp_m_s','depth_m','lat','lon');
    D = read_source(src);
    A = extract_native(D,src,'slice','depth',4000);
    assert(isa(A.Vp_m_s,'single') && isequaln(A.Vp_m_s,reshape(Vp_m_s(2,:,:),3,4)));
    src = fullfile(folder,'103.5_31.MOD');
    write_sample(src,sprintf('3 3.4\n5 3.6\n10 3.7\n'));
    A = full_result(read_source(src),src);
    assert(A.dimension==1 && isequal(A.Vs_km_s,[3.4;3.6;3.7]) && ~isfield(A,'Vp_km_s'));
    % 换电脑时常见的输入情况。中文目录、空格、引号、Windows 换行和不同扩展名。
    work = fullfile(folder,'便携 测试');
    mkdir(work);
    f = fullfile(work,'样本 模型.CSV');
    fid = fopen(f,'wb','n','UTF-8');
    assert(fid>=0);
    closeFile = onCleanup(@() fclose(fid));
    fprintf(fid,'%s',sprintf(['"经度","纬度","深度(km)","纵波速度(km/s)"\r\n' ...
        '"103","30","5","5.75"\r\n"104","30","5","6"\r\n']));
    clear closeFile;
    P = velocity_raw_ui_v2(['"' f '"'],'all','OutputDir',work);
    assert(isequal(P.Vp_km_s,[5.75;6]) && P.depth_km==5);
    f = fullfile(work,'model.DAT');
    write_sample(f,sprintf('10 5 6D+0\n20 5 -1D+0\n'));
    A = velocity_raw_ui_v2(f,'all','Columns','x z Vp','OutputDir',work);
    B = velocity_raw_ui_v2(f,'all','OutputDir',work,'Columns','x z Vp');
    assert(isequal(A.Vp,[6;-1]) && ~strcmp(A.saved_files.Vp,B.saved_files.Vp));
    assert(isfile(A.saved_files.Vp) && isfile(B.saved_files.Vp));
    % MAT 建在旧位置、只保留 R 中的坐标，移动以后仍可读取。
    f = fullfile(work,'copied.mat');
    R = struct('dimension',2,'axis_order',{{'depth_m','x_m'}}, ...
        'depth_m',[1;2],'x_m',[2;4;6],'source_file','old_location.txt');
    Vs = single([0 NaN 2;-2 3 4]);
    save(f,'R','Vs');
    B = full_result(read_source(f),f);
    assert(strcmp(B.input_file,f) && isequaln(B.Vs,Vs) && isequal(B.x_m,R.x_m));
    assert(strcmp(absolute_path('models'),fullfile(pwd,'models')));
    % 同一目录的多个剖面，MOD 扩展名允许大小写混用。
    modDir = fullfile(work,'Vs profiles.1');
    mkdir(modDir);
    write_sample(fullfile(modDir,'101_30.mod'),sprintf('0 3.1\n5 3.3\n'));
    write_sample(fullfile(modDir,'102_30.MOD'),sprintf('0 3.4\n5 3.6\n'));
    B = full_result(read_source(modDir),modDir);
    assert(B.dimension==2 && isequal(B.Vs_km_s,[3.1 3.4;3.3 3.6]));
    % 整个 MOD 文件夹组成三维模型。核对原始深度、经纬度次序、波型和读回值。
    write_sample(fullfile(modDir,'101_31.mod'),sprintf('0 3.2\n5 3.5\n'));
    write_sample(fullfile(modDir,'102_31.mod'),sprintf('0 3.6\n5 3.8\n'));
    D = read_source(modDir);
    B = full_result(D,modDir);
    assert(isequal(size(B.Vs_km_s),[2 2 2]) && isequal(B.depth_km,[0;5]));
    assert(isequal(B.velocity_fields,{'Vs_km_s'}) && ~isfield(B,'Vp_km_s'));
    P = velocity_raw_ui_v2(modDir,'slice','depth',5,'OutputDir',work);
    assert(isequal(P.Vs_km_s,[3.3 3.6;3.5 3.8]) && ~isfield(P.saved_files,'Vp'));
    T = load(P.saved_files.Vs);
    assert(strcmp(T.R.velocity_unit,'km/s') && isequal(T.Vs,P.Vs_km_s));
    must_fail(@() extract_native(D,modDir,'slice','depth',4),'Longmenshan:NotANode');
    % 明确写了米制的文件必须保留原值，单位不一致时不允许合并。
    metric = fullfile(modDir,'103_31.mod');
    write_sample(metric,sprintf('depth(m) Vs(m/s)\n0 3300\n5000 3560\n'));
    T = full_result(read_source(metric),metric);
    assert(isequal(T.depth_m,[0;5000]) && isequal(T.Vs_m_s,[3300;3560]));
    must_fail(@() read_source(modDir),'Longmenshan:Units');
    % 这里只检查路径字符串，不读取示例盘符或网络共享。
    if ispc
        assert(strcmp(absolute_path('D:/data/test.txt'),'D:\data\test.txt'));
        assert(strcmp(absolute_path('\\server\share\model.mat'),'\\server\share\model.mat'));
    else
        must_fail(@() absolute_path('D:\data\test.txt'),'Longmenshan:OtherOS');
    end
    report = struct('passed',true);
    fprintf('已核对原始节点、缺测、单位、精度和分波保存。\n');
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
    write_sample(path,sprintf(['lon,lat,depth(km),Vp(km/s),Vs(km/s)\n' ...
        '101,30,0,5,3\n101,31,0,6,3\n102,30,0,7,4\n102,31,0,8,4\n' ...
        '101,30,10,7,4\n101,31,10,8,4\n102,30,10,9,5\n102,31,10,10,5\n']));
    fig = velocity_window();
    win = onCleanup(@() delete(fig));
    setappdata(fig,'RawSelfTest',true);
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
    assert(isequal(pos.Items(:),{'0';'10'}) && strcmp(pos.Editable,'off'));
    pos.Value = 2;
    feval(pos.ValueChangedFcn,pos,[]);
    cellPlot = control('RawCells');
    assert(isequal(cellPlot.FaceVertexCData,[7;8;9;10]) && strcmp(cellPlot.FaceColor,'flat'));
    wave.Value = 'Vs';
    feval(wave.ValueChangedFcn,wave,[]);
    assert(strcmp(png.Enable,'on'));
    cellPlot = control('RawCells');
    assert(isequal(cellPlot.FaceVertexCData,[4;4;5;5]));
    drawnow;
    feval(png.ButtonPushedFcn,png,[]);
    assert(isfile(fullfile(folder,'figures','示例_10km_raw_Vs.png')));
    feval(saveButton.ButtonPushedFcn,saveButton,[]);
    P = load(fullfile(folder,'Vp','示例_10km_raw_Vp.mat'));
    S = load(fullfile(folder,'Vs','示例_10km_raw_Vs.mat'));
    assert(isequal(P.Vp,[7 9;8 10]) && isequal(S.Vs,[4 5;4 5]));
    assert(~isfield(P,'Vs') && ~isfield(S,'Vp') && P.R.depth_km==10 && S.R.depth_km==10);
    % 再切换为只有 Vs 的文件夹，检查界面没有沿用上一份模型的 Vp。
    modDir = fullfile(folder,'横波 MOD');
    mkdir(modDir);
    write_sample(fullfile(modDir,'101_30.mod'),sprintf('3 3.1\n5 3.2\n'));
    write_sample(fullfile(modDir,'101_31.mod'),sprintf('3 3.3\n5 3.4\n'));
    write_sample(fullfile(modDir,'102_30.mod'),sprintf('3 3.5\n5 3.6\n'));
    write_sample(fullfile(modDir,'102_31.mod'),sprintf('3 3.7\n5 3.8\n'));
    pathBox.Value = modDir;
    feval(loadButton.ButtonPushedFcn,loadButton,[]);
    assert(numel(mode.Items)==4 && isscalar(wave.Items) && strcmp(wave.Value,'Vs'));
    mode.Value = mode.Items{2};
    feval(mode.ValueChangedFcn,mode,[]);
    assert(isequal(pos.Items(:),{'3';'5'}));
    pos.Value = 2;
    feval(pos.ValueChangedFcn,pos,[]);
    cellPlot = control('RawCells');
    assert(isequal(cellPlot.FaceVertexCData,[3.2;3.4;3.6;3.8]));
    report = struct('passed',true);
    fprintf('窗口自检通过。已检查原始坐标列表、色块数值、波型切换、成图与分波保存。\n');
end

% ============================ 图形界面 ============================
function fig = velocity_window(initialPath)
    if nargin==0, initialPath = ''; end
    if verLessThan('matlab','9.8')
        error('Velocity:Desktop','图形界面需要 MATLAB R2020a 或更新版本，建议 R2021b 及以上。');
    end
    screen = get(groot,'ScreenSize');
    if ~strcmpi(get(groot,'Units'),'pixels')
        oldUnits = get(groot,'Units');
        restoreUnits = onCleanup(@() set(groot,'Units',oldUnits));
        set(groot,'Units','pixels');
        screen = get(groot,'ScreenSize');
        clear restoreUnits;

    end
    w = min(1150,max(620,screen(3)-70));
    h = min(770,max(440,screen(4)-110));
    fig = uifigure('Name','速度模型提取与成图 · 原始节点 V2','Visible','off', ...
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
        if ~isempty(initialPath)
            c.path.Value = initialPath;
            drawnow;
            read_model();
        end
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
        reset_position();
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
        c.hint.Text = '只读原始节点，保留原值和单位。';
        clear_plot('选取模型后，在这里预览速度分布');
        status('选取文件会自动读取。手动粘贴路径或更改列序后，请点击“读取”。');
    end

    function pick_file(~,~)
        [file,folder] = uigetfile({['*.txt;*.dat;*.csv;*.tsv;*.asc;*.xyz;*.sea_level;*.mat;*.mod;' ...
                '*.TXT;*.DAT;*.CSV;*.TSV;*.ASC;*.XYZ;*.SEA_LEVEL;*.MAT;*.MOD'],'速度模型'; ...
            '*.mat','MAT 文件';'*.mod','单点横波模型';'*','全部文件'},'选择速度模型');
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
            raw = read_source(path,schema,dlg);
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
            if isappdata(fig,'RawSelfTest'), rethrow(err); end
            % 保留出错位置，便于区分数据问题、旧版程序和界面问题。
            detail = err.message;
            if ~isempty(err.stack)
                detail = sprintf('%s\n\n%s  第 %d 行',detail,err.stack(1).name,err.stack(1).line);
            end
            fprintf(2,'%s\n',getReport(err,'extended','hyperlinks','off'));
            uialert(fig,detail,'读取失败 · V2');
        end
    end

    function reset_position()
        c.position.Enable = 'off';
        c.position.ItemsData = [];
        c.position.Items = {'选择切片后可用'};
        c.position.Value = c.position.Items{1};
    end

    function new_mode(~,~)
        if isempty(origin)
            return;
        end
        k = find(strcmp(c.mode.Items,c.mode.Value),1)-1;
        reset_position();
        if k==0
            c.coord.Text = '坐标值';
        else
            [~,caption] = axis_caption(data.labels{k});
            c.coord.Text = caption;
            nodes = axis_nodes(data,k);
            % 文字只负责显示，真正取数用对应的原始下标，避免小数显示精度影响结果。
            labels = arrayfun(@(v) sprintf('%.15g',v),nodes(:).','UniformOutput',false);
            if numel(unique(labels))~=numel(nodes)
                labels = arrayfun(@(v) sprintf('%.17g',v),nodes(:).','UniformOutput',false);
            end
            c.position.Items = labels;
            c.position.ItemsData = 1:numel(nodes);
            c.position.Value = find(nodes==central_coord(data,k),1);
            c.position.Enable = 'on';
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
                    if endsWith(source,'.mat','IgnoreCase',true)
                        c.hint.Text = '显示 MAT 中已有的数值。如需原始层位，请选模型源文件。';
                    else
                        c.hint.Text = '已直接提取原始数据，无需选择切片。';
                    end
                end
            else
                nodes = axis_nodes(data,k);
                value = nodes(c.position.Value);
                r = extract_native(data,source,'slice',k,value);
                if ~isempty(layout)
                    r.input_layout = layout;
                end
                if isfield(r,'node_present') && ~all(r.node_present(:))
                    c.hint.Text = sprintf('原始记录 %d / %d 个位置，其余留空。', ...
                        nnz(r.node_present),numel(r.node_present));
                else
                    c.hint.Text = '只提取所选原始坐标，图中的色块直接对应各采样值。';
                end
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
            if isappdata(fig,'RawSelfTest'), rethrow(err); end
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
            r = preview_plane(data,output);
            c.stats.Text = plot_velocity(c.axes,r,key,c.font);
            c.stats.Tooltip = c.stats.Text;
            plane = r;
            c.png.Enable = 'on';
            if endsWith(source,'.mat','IgnoreCase',true)
                status('按 MAT 已有数值显示。已在其他步骤处理过的数据无法自动还原，请核对来源。');
            elseif isfield(data,'inferred_columns')
                status(['无表头，按 ' data.inferred_columns ' 读取。列顺序不符时请填写“列序或变量”并重新读取。']);
            elseif output.dimension==3
                status('预览为一个二维切面。需要单独保存切片时，请在左侧更改提取方式。');
            else
                status('预览切换只影响图片。MAT 分波保留原值和缺测标记，同名文件自动编号。');
            end
        catch err
            if isappdata(fig,'RawSelfTest'), rethrow(err); end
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
            if ~isappdata(fig,'RawSelfTest')
                uialert(fig,strjoin(paths,sprintf('\n\n')),'保存完成','Icon','success');
            end
        catch err
            clear done;
            status(err.message);
            if isappdata(fig,'RawSelfTest'), rethrow(err); end
            uialert(fig,[err.message newline '若目录只读，请点“更改目录”选择可写位置。'],'保存失败');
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
            base = fullfile(folder,[raw_name(stem) '_' c.wave.Value]);
            file = [base '.png'];
            n = 1;
            while isfile(file) || isfolder(file)
                n = n+1;
                file = sprintf('%s_%02d.png',base,n);
            end
            % 先写临时 PNG，避免导出中断时留下半张图。
            tmpPng = [tempname(folder) '.png'];
            cleanupPng = onCleanup(@() remove_temp_file(tmpPng));
            exportgraphics(c.axes,tmpPng,'Resolution',300,'BackgroundColor','white');
            if isfile(file) || isfolder(file)
                error('Velocity:Exists','已存在同名图片，请重试。');
            end
            [ok,msg] = movefile(tmpPng,file);
            if ~ok
                error('Velocity:SavePNG','无法保存图片。%s',msg);
            end
            status(['图片已保存    ' file]);
            fprintf('图片已保存到 %s\n',file);
        catch err
            status(err.message);
            if isappdata(fig,'RawSelfTest'), rethrow(err); end
            uialert(fig,[err.message newline '若目录只读，请点“更改目录”选择可写位置。'],'导出失败');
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
        'Padding',[14 10 14 12],'RowSpacing',10);
    if isprop(root,'BackgroundColor')
        root.BackgroundColor = pale;
    end
    % 屏幕较小时可以滚动到全部控件，不改变系统缩放或 MATLAB 的全局设置。
    if isprop(root,'Scrollable')
        root.Scrollable = 'on';
        root.RowHeight = {50,36,max(454,fig.Position(4)-208),38,22};
        root.ColumnWidth = {max(790,fig.Position(3)-32)};
        fig.AutoResizeChildren = 'off';
        fig.SizeChangedFcn = @(obj,~) resize_layout(obj,root);
    end

    head = ui_grid(root,1,1,{32},{'1x',112},navy,[16 9 12 9]);
    lbl = ui_text(head,1,1,'速度模型提取与成图 · 原始节点 V2',font,white,19);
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
    if isprop(side,'Scrollable')
        side.Scrollable = 'on';
    end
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
    c.position = uidropdown(side,'Items',{'选择切片后可用'},'Editable','off', ...
        'FontName',font,'FontSize',14,'FontColor',ink,'BackgroundColor',white);
    c.position.Tooltip = '列表只包含文件里的原始坐标，不会自动选相邻层。';
    c.position.Tag = 'SliceValue';
    c.hint = ui_text(side,11,[1 2],'',font,muted,13);
    if isprop(c.hint,'WordWrap')
        c.hint.WordWrap = 'on';
    end
    c.summary = ui_text(side,12,[1 2],'',font,teal,14);
    c.summary.FontWeight = 'bold';

    chart = ui_grid(body,1,2,{34,'1x',24},{'1x',112,110},white,[15 12 15 12]);
    lbl = ui_text(chart,1,1,'原始采样预览',font,navy,16);
    lbl.FontWeight = 'bold';
    c.wave = uidropdown(chart,'Items',{'波型'},'FontName',font,'FontSize',14, ...
        'FontColor',ink,'BackgroundColor',white,'Tag','PreviewWave');
    place(c.wave,1,2);
    c.wave.Tooltip = '选择预览和导出图片的波型，MAT 分开保存文件中存在的各波型。';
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

function resize_layout(fig,root)
    if isvalid(root)
        root.RowHeight = {50,36,max(454,fig.Position(4)-208),38,22};
        root.ColumnWidth = {max(790,fig.Position(3)-32)};
    end
end

function place(control,row,col)
    control.Layout.Row = row;
    control.Layout.Column = col;
end

function g = ui_grid(parent,row,col,heights,widths,bg,padding)
    g = uigridlayout(parent,[numel(heights) numel(widths)],'RowHeight',heights, ...
        'ColumnWidth',widths,'Padding',padding,'RowSpacing',6,'ColumnSpacing',9);
    if isprop(g,'BackgroundColor')
        g.BackgroundColor = bg;
    end
    place(g,row,col);
end

function l = ui_text(parent,row,col,txt,font,color,sz)
    l = uilabel(parent,'Text',txt,'FontName',font,'FontSize',sz,'FontColor',color);
    if isprop(l,'Interpreter')
        l.Interpreter = 'none';
    end
    place(l,row,col);
end

function e = ui_field(parent,row,col,hint,font)
    e = uieditfield(parent,'text','FontName',font,'FontSize',13, ...
        'BackgroundColor',[1 1 1],'FontColor',[.1 .2 .25]);
    if isprop(e,'Placeholder')
        e.Placeholder = hint;
    else
        e.Tooltip = hint;
    end
    place(e,row,col);
end

function b = ui_button(parent,row,col,txt,font,bg,fg)
    b = uibutton(parent,'push','Text',txt,'FontName',font,'FontSize',14,'FontWeight','bold', ...
        'BackgroundColor',bg,'FontColor',fg);
    place(b,row,col);
end

function font = velocity_font()
    font = get(groot,'DefaultAxesFontName');
    try
        fonts = listfonts;
    catch
        return;
    end
    options = {'Noto Sans CJK SC','Microsoft YaHei','PingFang SC','Source Han Sans SC', ...
        'Microsoft YaHei UI','Heiti SC','WenQuanYi Micro Hei','SimHei','SimSun', ...
        'Noto Sans SC','Noto Sans CJK JP'};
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
    lines = {'文件选择后自动读取。也可粘贴本机路径，再点“读取”。', ...
        '可用当前文件夹或程序目录下的相对路径。压缩包请先解压。', ...
        '源文件夹只读时，点击“更改目录”，选择本机可写文件夹。', ...
        '支持 CSES、LMS、SWChinaCVM、TXT / DAT / CSV / TSV / ASC / XYZ、MAT 及 经度_纬度.mod。', ...
        '单个 MOD 为深度与 Vs 曲线。选择 MOD 文件夹可合并同一目录的多条曲线。', ...
        '', ...
        '文本列序平时留空。若列名缺失或不符，按从左到右的列序填写后重新读取。', ...
        '例如  lon lat depth Vp Vs   或   x(m) z(m) Vp(m/s) skip', ...
        '多余列填 skip，缺测值写 NaN。纯矩阵只填 Vp、Vs 或 velocity。', ...
        '原样保留坐标和速度。m、m/s 不换算。0、负值和缺测标记均保留。', ...
        '', ...
        'MAT 可读本程序保存的 R，或顶层 Vp、Vs、Vp_km_s、Vs_km_s、Vp_m_s、Vs_m_s、V、vel、velocity。', ...
        '变量名不同时，可在“列序或变量”填 Vp=vp0 Vs=vs0，或填 Vp_m_s=model x_m=X z_m=Z。', ...
        '未标单位的 MAT 保留原单位。无坐标时按整数下标切片，同长度坐标默认按 z、y、x 顺序。', ...
        '', ...
        '三维可选全部或下拉框中的原始坐标。缺测位置留空，不平滑、不插值。', ...
        '输入 MAT 可能已有处理历史。保存时标记 raw 仅表示本次按输入点提取。MAT 分波保存，PNG 导出当前预览。'};
    uialert(fig,strjoin(lines,newline),'读取和保存说明','Icon','info');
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
        case {'depth_m','z_m'}
            kind = 'z'; label = '深度 (m)';
        case {'depth','dep','z'}
            kind = 'z'; label = '深度 (原单位)';
        case {'latitude_deg','latitude','lat'}
            kind = 'lat'; label = '纬度 (°)';
        case {'longitude_deg','longitude','lon'}
            kind = 'lon'; label = '经度 (°)';
        case {'x','y'}
            kind = lower(name); label = upper(name);
        case {'x_m','y_m'}
            kind = lower(name(1)); label = [upper(name(1)) ' (m)'];
        case {'distance_m','dist_m'}
            kind = 'x'; label = '距离 (m)';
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
        items = {'一维采样点 · 直接提取'};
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
            coord = z(ceil(numel(z)/2));
        else
            coord = common(ceil(numel(common)/2));
        end
    end
end

function plane = preview_plane(data,r)
    plane = r;
    if r.dimension~=3
        return;
    end
    kinds = cellfun(@axis_caption,r.axis_order,'UniformOutput',false);
    k = find(strcmp(kinds,'z'),1);
    if isempty(k)
        k = 3;
    end
    % 完整模型只预览中央原始层。切换波型时始终保留同一层位。
    h = central_coord(data,k);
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
    v = r.(key);
    valid = isfinite(v);
    if ~any(valid(:))
        error('Longmenshan:NoData','当前波型没有可显示的有限值，仍可按原样保存 MAT。');
    end
    low = double(min(v(valid)));
    high = double(max(v(valid)));
    colorbar(ax,'off');
    cla(ax,'reset');
    axis(ax,'on');
    ink = [.12 .24 .32];
    unit = field_unit(key,r);
    if strcmp(unit,'source_native')
        unit = '原单位';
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
    if isfield(r,'input_file') && endsWith(r.input_file,'.mat','IgnoreCase',true)
        heading = [heading '  (MAT)'];
    end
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
        plot(ax,x(valid),y(valid),'o','LineStyle','none','Color',[.02 .42 .45], ...
            'MarkerSize',5,'MarkerFaceColor',[.02 .42 .45]);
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
            note = '    ·    灰色为空位或非有限值';
        end
    end
    set(ax,'Box','on','Layer','top','TickDir','out','XColor',ink,'YColor',ink, ...
        'FontName',font,'FontSize',11,'LineWidth',.8,'TickLabelInterpreter','none');
    xlabel(ax,xlab,'FontName',font,'Color',ink,'Interpreter','none');
    ylabel(ax,ylab,'FontName',font,'Color',ink,'Interpreter','none');
    title(ax,heading,'FontName',font,'FontSize',14,'Color',ink,'FontWeight','bold','Interpreter','none');
    stats = sprintf('原值  %.7g ～ %.7g %s    ·    有限值  %d / %d%s', ...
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
    % 每个原始节点画一个独立的纯色色块。边界仅用于排布色块，不参与速度计算。
    % 等间隔、不等间隔和起伏地表共用这一个绘图函数。空位不画。
    keep = isfinite(v);
    [row,col] = find(keep);
    xe = cell_edges(x);
    ye = cell_edges(y);
    if isvector(y)
        top = row;
    else
        top = sub2ind(size(ye),row,col);
    end
    left = xe(col);
    right = xe(col+1);
    upper = ye(top);
    lower = ye(top+1);
    n = numel(row);
    vertices = [left upper;right upper;right lower;left lower];
    faces = reshape(1:4*n,n,4);
    patch(ax,'Vertices',vertices,'Faces',faces,'FaceVertexCData',double(v(keep)), ...
        'FaceColor','flat','EdgeColor','none','CDataMapping','scaled','Tag','RawCells');
    view(ax,2);
    xlim(ax,[min(xe(:)) max(xe(:))]);
    ylim(ax,[min(ye(:)) max(ye(:))]);
    if high==low
        % 只有一种颜色时仍需给 MATLAB 一个非零色标范围。
        margin = max(1,abs(low))*.01;
        low = low-margin;
        high = high+margin;
    end
    set(ax,'Color',[.88 .91 .93],'CLim',[low high]);
    if exist('turbo','file') || exist('turbo','builtin')
        colormap(ax,flipud(turbo(256)));
    else
        colormap(ax,flipud(jet(256)));
    end
end

function edges = cell_edges(v)
    % 内部边界在相邻坐标中间，最外边界限制在实际坐标范围内。
    edges = [v(1,:);(v(1:end-1,:)+v(2:end,:))/2;v(end,:)];
end
