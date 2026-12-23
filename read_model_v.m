function [R, Vp, Vs] = read_model_v(file, varargin)
% 通用地震速度模型读取与提取程序
% 支持格式：TXT、DAT、CSV、TSV、ASC、XYZ、MAT、MOD
%
% 主要功能
% 1. 自动识别文件类型
% 2. 读取经度、纬度、深度
% 3. 提取 P 波速度 Vp
% 4. 提取 S 波速度 Vs
% 5. 自动判断一维、二维、三维模型
% 6. 提取指定深度或经纬度切片（只取原始节点）
% 7. Vp、Vs 分开保存 MAT 文件
%
% 在命令窗口输入 read_model_v，按提示操作即可。
% 也可以直接传入参数。以下例子假设数据在当前目录。
%   R = read_model_v('CSES_VM1.0.txt','all');
%   [R,Vp,Vs] = read_model_v('CSES_VM1.0.txt','slice','depth',10);
%   R = read_model_v('LMS_vel(1).txt','slice','lat',30.85);
%   R = read_model_v('SWChinaCVMv2.0.txt','slice','lon',103);
%   R = read_model_v('Shear_wave_velocity','all','OutputDir',pwd);
%
% 三个输出怎么读
%   R 是记录坐标和结果的结构体。R.saved_files 里可以看保存位置。
%   Vp 和 Vs 是速度矩阵，缺少的波型返回 []，缺测的网格点保留 NaN。
%   R.axis_order 说明矩阵每一维对应的坐标。例：纬度在前，就表示行是纬度。
%   输入文件旁会创建 Vp 或 Vs 子目录。同名结果自动编号，不覆盖。
% 文本默认深度 km、速度 km/s。表头也可以写成 depth(m) Vp(m/s)。
% 三维文本模型按 [深度, 纬度, 经度] 排列。MAT 以 R.axis_order 为准。
% 阅读提示：先看下面五步。想知道怎么截取一层，直接查找 take_slice。

%% 第一步：输入路径，确定保存位置
% file 是路径。varargin 是可选的附加参数，如 'slice','depth',10。
if nargin == 0
    file = input('请输入模型文件路径或 MOD 文件夹路径 > ','s');
end
[file,folder,name,ext] = model_path(file);
% 最后两个参数可用来指定保存位置。一般直接使用默认文件夹。
if numel(varargin)>=2 && strcmpi(varargin{end-1},'OutputDir')
    folder = strtrim(char(varargin{end}));
    if startsWith(folder,['~' filesep])
        folder = fullfile(getenv('HOME'),folder(3:end));
    end
    varargin(end-1:end) = [];
end

%% 第二步：按扩展名选择读取方法。读取后，Vp 和 Vs 仍然是完整数据
switch ext
    case '.mat'
        [R,Vp,Vs] = read_mat(file);
    case '.mod'
        [R,Vp,Vs] = read_mod(file);
    case {'.txt','.dat','.csv','.tsv','.asc','.xyz','.sea_level'}
        [R,Vp,Vs] = read_text(file,isempty(varargin));
    otherwise
        error('不支持该格式。压缩包请先解压。');
end

%% 第三步：判断维数。例如深度只有 5 km 这一层，经纬度都变化，就是二维图
[R,Vp,Vs] = check_model(R,Vp,Vs);
R.source_file = file;
R.source_dimension = numel(R.axis_order);
R.mode = 'all';
fprintf('\n%s，%d 维模型，尺寸 %s\n',R.format,R.source_dimension,mat2str(R.source_size));
show_axes(R);

%% 第四步：一维、二维直接保留。三维可以选全部或切片
if R.source_dimension == 3
    [axisID,value] = choose_slice(R,varargin);
    if axisID > 0
        axisName = R.axis_order{axisID};
        coord = R.(axisName);     % 如 axisName 是 'depth_km'，这里就是 R.depth_km
        Vp = take_slice(Vp,axisID,coord,value);
        Vs = take_slice(Vs,axisID,coord,value);

        % 起伏地表模型的深度也是三维数组，竖切面需要同时切深度。
        if axisID~=1 && isfield(R,'depth_km') && ~isvector(R.depth_km)
            R.depth_km = take_slice(R.depth_km,axisID,coord,value);
        end
        R.(axisName) = value;
        R.axis_order(axisID) = [];
        R.mode = 'slice';
        R.slice_axis = axisName;
        R.slice_value = value;
        name = slice_name(name,axisName,value);
    end
elseif ~isempty(varargin) && ~is_all(varargin)
    error('输入已经是 %d 维。请直接传入路径，不需要再切片。',R.source_dimension);
end
R.dimension = numel(R.axis_order);

%% 第五步：分别保存有数据的波型
if ~any(isfinite(Vp(:)))
    Vp = [];
end
if ~any(isfinite(Vs(:)))
    Vs = [];
end
if isempty(Vp) && isempty(Vs)
    error('所选位置没有有效速度，未写入文件。');
end
R = save_results(R,Vp,Vs,folder,name);
fprintf('提取完成，%d 维，矩阵顺序为 %s。\n',R.dimension,strjoin(R.axis_order,', '));
end

%% 切片的核心。固定一个下标，保留其余两个方向
function plane = take_slice(V,axisID,coord,value)
plane = [];
if isempty(V), return; end
if isvector(coord)
    % k 是要取的第几层。例如深度为 [0, 5, 10]，取 5 km 时 k 就是 2。
    k = find(double(coord)==value,1);
    switch axisID
        case 1
            plane = squeeze(V(k,:,:));  % 固定深度，行是纬度，列是经度
        case 2
            plane = squeeze(V(:,k,:));  % 固定纬度，行是深度，列是经度
        case 3
            plane = V(:,:,k);          % 固定经度，行是深度，列是纬度
    end
else
    % 地表起伏时，各经纬度位置的同一层号可能深度不同。
    % 只保留实际深度相等的节点，其他位置留 NaN。
    hit = find(double(coord)==value);
    plane = nan(size(V,2),size(V,3));
    columns = ceil(hit/size(V,1));
    plane(columns) = V(hit);
end
end

%% 处理文件路径。以下辅助函数按需阅读
function [file,folder,name,ext] = model_path(file)
file = strtrim(char(file));
if numel(file)>=2 && any(file(1)==[char(39),char(34)]) && file(end)==file(1)
    file = file(2:end-1);                % 粘贴的路径可能带引号
end
if startsWith(file,['~' filesep])
    file = fullfile(getenv('HOME'),file(3:end));
end
if isempty(file) || (~isfile(file) && ~isfolder(file))
    error('找不到文件或文件夹，请检查路径。');
end
if ~startsWith(file,filesep) && isempty(regexp(file,'^[A-Za-z]:[\\/]','once'))
    file = fullfile(pwd,file);          % 相对路径补上当前工作目录
end
file = regexprep(file,'[\\/]+$','');
[folder,name,ext] = fileparts(file);
ext = lower(ext);
if isfolder(file)
    folder = file;
    ext = '.mod';
elseif strcmp(ext,'.mat')
    [parent,last] = fileparts(folder);
    if any(strcmpi(last,{'Vp','Vs'})) && endsWith(name,['_',last],'IgnoreCase',true)
        folder = parent;                 % 防止重复读取后出现 Vp/Vp
        name = name(1:end-3);
    end
end
end

%% 读取文本。CSES 是按块保存的，其余常用文件是一行一个采样点
function [R,Vp,Vs] = read_text(file,interactive)
[~,name,ext] = fileparts(file);
if ~isempty(regexpi(name,'resolution|moho|readme|prfCCP','once'))
    error('该文件是辅助资料，请选择速度模型。');
end
[values,columns,counts] = numbers_in_file(file);
if isempty(columns) && counts(1)==3
    n = values(1:3);
    if all(n>0 & n==fix(n)) && numel(values)==3+sum(n)+2*prod(n)
        [R,Vp,Vs] = read_cses(values);
        return;
    end
    if startsWith(name,'CSES','IgnoreCase',true)
        error('CSES 的网格大小与实际数据总数不符，请检查文件是否完整。');
    end
end
if any(counts~=counts(1)), error('文本中各行的列数不一致。'); end
A = reshape(values,counts(1),[]).';      % 每行还原成一个采样点

% 没有列名时，只采用有明确约定的格式。列意不明时不猜波型。
if isempty(columns)
    if any(strcmpi(name,{'vp','vs'}))
        columns = {lower(name)};
    elseif size(A,2)==5
        if any(A(:,4)>0 & A(:,4)<A(:,5))
            error('无表头的五列数据无法确认波型，请注明各列含义。');
        end
        columns = {'lon','lat','depth','vp','vs'};
        fprintf('无表头，按 lon lat depth Vp Vs 读取。\n');
    elseif size(A,2)==6 && startsWith(name,'LMS','IgnoreCase',true)
        columns = {'lat','lon','depth','vp','avg','dvp'};
    elseif interactive
        fprintf('文件共 %d 列。第一行数据为 %s\n',size(A,2),mat2str(A(1,:)));
        line = input('请按顺序输入列名，如 lon lat Vp。纯矩阵只填 Vp 或 Vs > ','s');
        columns = regexp(lower(strtrim(line)),'[\s,;]+','split');
    else
        error(['缺少列名。请在首行注明各列，例如 lon lat Vp、depth Vs 或 lon lat depth Vp Vs。' ...
               '纯速度矩阵只需在首行写 Vp 或 Vs。']);
    end
end
[A,columns] = text_units(A,columns);
if isscalar(columns) && any(strcmp(columns{1},{'vp','vs'}))
    Vp = []; Vs = [];
    if strcmp(columns{1},'vp'), Vp = A; else, Vs = A; end
    R = index_axes(A);
    R.format = '速度矩阵';
    R.velocity_unit = 'km/s';
    return;
end
if numel(columns)~=size(A,2), error('列名个数和数据列数不一致。'); end
[R,Vp,Vs] = table_grid(A,columns);
if contains(lower(name),'lms_vel'), R.format = 'LMS'; end
if startsWith(name,'SWChinaCVM','IgnoreCase',true)
    R.format = 'SWChinaCVM';
    if contains(lower([name ext]),'sea_level') || strcmpi(name,'SWChinaCVM1.0')
        R.depth_reference = 'sea_level';
    elseif any(strcmpi(name,{'SWChinaCVMv1.0','SWChinaCVMv2.0'}))
        R.depth_reference = 'ground_surface';
    end
end
end

function [values,columns,counts] = numbers_in_file(file)
% 空格、制表符和逗号都可以分隔数字。先读表头，再逐行核对列数。
lines = regexp(strrep(fileread(file),char(65279),''),'\r\n?|\n','split');
lines = strtrim(lines);
lines(cellfun('isempty',lines)) = [];
columns = {};
i = 1;
while i<=numel(lines)
    line = lower(lines{i});
    if ~isempty(regexp(line,'^[+-]?(\d|\.\d|nan(?![a-z])|inf(?![a-z]))','once')), break; end
    if ~startsWith(line,{'#','%'}) || contains(line,{'vp','vs'})
        line = regexprep(line,'^[#%\s]+|["'']','');
        line = regexprep(line,'\s*[\[(](km|m)/s[\])]','_$1_s');
        line = regexprep(line,'\s*[\[(](km|m|deg)[\])]','_$1');
        columns = regexp(strtrim(line),'[\s,;/]+','split');
    end
    i = i+1;
end
lines = regexprep(lines(i:end),'\s*[#%].*$','');
lines(cellfun('isempty',lines)) = [];
if isempty(lines), error('文件没有数字。'); end
if any(~cellfun('isempty',regexp(lines,'^[,;]|[,;]\s*[,;]|[,;]$','once')))
    error('存在空字段，请用 NaN 标出缺测点。');
end
lines = regexprep(lines,'[,;]',' ');
counts = cellfun(@numel,regexp(lines,'\S+','match'));
text = strjoin(lines,' ');
[values,count,~,next] = sscanf(text,'%f');
if count~=sum(counts) || ~isempty(strtrim(text(next:end)))
    error('数据区存在非数值或损坏的记录。');
end
end

function [A,names] = text_units(A,names)
% 文本默认深度 km、Vp 和 Vs 为 km/s。明确标注 m 或 m/s 时才做换算。
for k = 1:numel(names)
    key = names{k};
    if endsWith(key,{'_m','_m_s'}) && startsWith(key,{'lon','lat'})
        error('经纬度应以度表示。米制坐标请写成 x(m) 或 y(m)。');
    end
    if endsWith(key,{'_m','_m_s'})
        if isscalar(names)
            A = A/1000;
        elseif k<=size(A,2)
            A(:,k) = A(:,k)/1000;
        end
    end
    names{k} = regexprep(key,'_(km_s|m_s|km|m|deg)$','');
end
end

function [R,Vp,Vs] = read_cses(a)
% 首行是纬度、经度、深度点数，之后依次为三个坐标向量、Vp 块、Vs 块。
ny = a(1); nx = a(2); nz = a(3);
R.format = 'CSES';
R.depth_reference = 'sea_level';
R.velocity_unit = 'km/s';
R.axis_order = {'depth_km','latitude_deg','longitude_deg'};
R.latitude_deg  = a(4:3+ny);
R.longitude_deg = a(4+ny:3+ny+nx);
R.depth_km      = a(4+ny+nx:3+ny+nx+nz);

% 原文件中深度变化最快，其次是经度。调换后两维，统一成 [深度,纬度,经度]。
first = 4+ny+nx+nz;
N = nz*ny*nx;
Vp = reshape(a(first:first+N-1),[nz nx ny]);
Vs = reshape(a(first+N:end),[nz nx ny]);
Vp = permute(Vp,[1 3 2]);
Vs = permute(Vs,[1 3 2]);
end

%% 单个 经度_纬度.mod 是一条 Vs 曲线。选文件夹时，把同目录的曲线合在一起。
function [R,Vp,Vs] = read_mod(file)
if isfolder(file)
    files = dir(file);
    files = files(~[files.isdir] & endsWith({files.name},'.mod','IgnoreCase',true) ...
        & ~startsWith({files.name},'.'));
else
    files = dir(file);
end
if isempty(files), error('该文件夹内没有 MOD 文件。'); end
rows = cell(numel(files),1);
for k = 1:numel(files)
    [~,name] = fileparts(files(k).name);
    xy = str2double(strsplit(name,'_','CollapseDelimiters',false));
    if numel(xy)~=2 || ~isreal(xy) || any(~isfinite(xy))
        error('MOD 文件请用 经度_纬度.mod 命名，例如 103.0_31.1.mod。');
    end
    [v,cols,widths] = numbers_in_file(fullfile(files(k).folder,files(k).name));
    if any(widths~=2), error('%s 应有深度和 Vs 两列。',files(k).name); end
    profile = reshape(v,2,[]).';
    if ~isempty(cols)
        [profile,cols] = text_units(profile,cols);
        if ~isequal(cols,{'depth','vs'}), error('MOD 表头应为 depth Vs。'); end
    end
    rows{k} = [repmat(xy,size(profile,1),1) profile];
end
[R,Vp,Vs] = table_grid(vertcat(rows{:}),{'lon','lat','depth','vs'});
R.format = 'MOD';
end

%% 把一行一个点的表格排成矩阵。只用 Vp、Vs 两列，忽略平均速度和扰动量
function [R,Vp,Vs] = table_grid(A,names)
x = column(A,names,{'lon','longitude','x'});
y = column(A,names,{'lat','latitude','y'});
z = column(A,names,{'depth','dep','z'});
p = column(A,names,{'vp'});
s = column(A,names,{'vs'});
if isempty(p) && isempty(s), error('表头必须标明 Vp 或 Vs。'); end
if isempty([x y z]) || any(~isfinite([x y z]),'all')
    error('坐标缺失，请检查经度、纬度或深度列。');
end

R.format = '速度表';
R.velocity_unit = 'km/s';
R.axis_order = {'depth_km','latitude_deg','longitude_deg'};
if any(strcmp(names,'x')), R.axis_order{3} = 'x'; end
if any(strcmp(names,'y')), R.axis_order{2} = 'y'; end

% 一条斜测线的经度和纬度一起变化，水平方向只有一个自由度。
track = [];
if numel(unique(z))>1 && numel(unique(x))>1 && numel(unique(y))>1
    [xy,~,station] = unique([x y],'rows');
    if rank(xy-xy(1,:),1e-8)==1 && any(ismember(names,{'lon','longitude'}))
        track = xy;
        x = station;
        y = [];
        R.axis_order{3} = 'station';
    end
end

% 例如只有经纬度的平面图，深度这一维只用一个下标占位，不生成虚构的深度。
N = size(A,1);
[ix,nx,X] = point_index(x,N);
[iy,ny,Y] = point_index(y,N);
[iz,nz,Z] = point_index(z,N);
R.(R.axis_order{3}) = X;
R.(R.axis_order{2}) = Y;
R.depth_km = Z;
if ~isempty(track)
    R.longitude_deg = track(:,1);
    R.latitude_deg = track(:,2);
    R.axis_order{2} = 'unused';    % 测线只有深度、测点两维，稍后删掉占位轴
    R.unused = [];
end
sz = [nz ny nx];
idx = sub2ind(sz,iz,iy,ix);
if numel(unique(idx))~=numel(idx), error('坐标节点重复，请核对数据。'); end

% 起伏地表模型每个位置的深度可能不同。逐列按深度排序并保留实际深度。
layers = size(A,1)/(nx*ny);
if layers>=2 && layers==fix(layers) && layers<nz && all(accumarray(iy+ny*(ix-1),1)==layers)
    [~,order] = sortrows([ix iy z],[1 2 3]);
    sz = [layers ny nx];
    R.depth_km = reshape(z(order),sz);
    idx(order) = (1:numel(order)).';
end
if prod(sz)>max(1e6,100*size(A,1))
    error('网格过于稀疏，请检查坐标列或各点深度是否一致。');
end

% 缺测位置留 NaN。没有某种波时返回空数组，不用另一种速度代替。
Vp = []; Vs = [];
if ~isempty(p)
    Vp = nan(sz);
    Vp(idx) = p;
end
if ~isempty(s)
    Vs = nan(sz);
    Vs(idx) = s;
end
end

function v = column(A,names,choices)
index = find(ismember(names,choices));
if numel(index)>1, error('同一物理量出现了多次，请核对列名。'); end
v = A(:,index);
end

function [index,n,axisValues] = point_index(v,rows)
if isempty(v)
    index = ones(rows,1);
    n = 1;
    axisValues = [];
else
    [axisValues,~,index] = unique(v);
    n = numel(axisValues);
end
end

%% 读取 MAT。优先使用以前保存的 R，也支持直接保存的 Vp、Vs 矩阵
function [R,Vp,Vs] = read_mat(file)
S = load(file,'-mat');
if isfield(S,'R') && isstruct(S.R) && isscalar(S.R)
    D = S.R;
else
    D = S;
end
[Vp,pUnit] = mat_wave(D,S,'vp');
[Vs,sUnit] = mat_wave(D,S,'vs');
if isempty(Vp) && isempty(Vs), error('MAT 中找不到 Vp 或 Vs。'); end
if ~isempty(Vp) && ~isempty(Vs) && ~strcmp(pUnit,sUnit)
    error('Vp 与 Vs 的单位标注不同，请先在 MAT 中统一。');
end
if isempty(Vp), example = Vs; else, example = Vp; end
R.format = 'MAT';
if isempty(Vp), R.velocity_unit = sUnit; else, R.velocity_unit = pUnit; end
if isfield(D,'depth_reference'), R.depth_reference = D.depth_reference; end

% 本程序以前保存的 MAT 已经记录了维度顺序，按原顺序读取。
if isfield(D,'axis_order')
    R.axis_order = reshape(cellstr(string(D.axis_order)),1,[]);
    fields = [R.axis_order,{'depth_km','latitude_deg','longitude_deg','x','y','z'}];
    for k = 1:numel(fields)
        key = fields{k};
        if isfield(D,key), R.(key) = D.(key); end
    end
    return;
end

% 普通 MAT 根据坐标向量长度找对应维度。等长时按深度、纬度、经度的顺序。
aliases = {{'depth_km','depth','dep','z','depth_m','z_m'}, ...
           {'latitude_deg','latitude','lat','y'}, {'longitude_deg','longitude','lon','x'}};
labels = {'depth_km','latitude_deg','longitude_deg'};
indices = index_axes(example);
R.axis_order = indices.axis_order;
sz = size(example);
for k = 1:3
    [v,name] = mat_value(D,aliases{k});
    if isempty(v), continue; end
    if ~isvector(v), error('MAT 中的 %s 应为坐标向量。',name); end
    if endsWith(name,'_m'), v = double(v)/1000; end
    if any(strcmp(name,{'x','y'})), labels{k} = name; end
    R.(labels{k}) = v(:);
    if isscalar(v), continue; end       % 例如切片文件中的 depth = 5
    dim = find(sz==numel(v),1);
    if isempty(dim), error('%s 的长度与速度矩阵不匹配。',name); end
    R.axis_order{dim} = labels{k};
    sz(dim) = 0;                        % 这一维已经有坐标了
end
for k = 1:numel(R.axis_order)
    name = R.axis_order{k};
    if startsWith(name,'dim'), R.(name) = indices.(name); end
end
end

function [v,unit] = mat_wave(D,S,wave)
% 优先读带单位的字段，避免同一波型被重复提取。
keys = {[wave '_km_s'],[wave '_m_s'],wave};
[v,key] = mat_value(D,keys);
if isempty(v), [v,key] = mat_value(S,keys); end
unit = 'source_native';                 % 未标单位时保留原值
if isfield(D,'velocity_unit'), unit = char(D.velocity_unit); end
if endsWith(key,'_m_s') || (strcmp(unit,'m/s') && strcmp(key,wave))
    v = double(v)/1000;
    unit = 'km/s';
elseif endsWith(key,'_km_s')
    unit = 'km/s';
end
end

function [v,key] = mat_value(S,keys)
v = []; key = '';
names = fieldnames(S);
for k = 1:numel(keys)
    id = find(strcmpi(names,keys{k}),1);
    if ~isempty(id)
        key = keys{k};
        v = S.(names{id});
        if ~isnumeric(v) || ~isreal(v), error('%s 必须是实数矩阵。',key); end
        return;
    end
end
end

function R = index_axes(A)
% 没有物理坐标时，用从 1 开始的下标，不把行号当成深度。
for k = 1:ndims(A)
    name = sprintf('dim%d',k);
    R.axis_order{k} = name;
    R.(name) = (1:size(A,k)).';
end
end

%% 检查坐标与速度大小，把长度为 1 的维度去掉
function [R,Vp,Vs] = check_model(R,Vp,Vs)
if ~isempty(Vp) && ~isempty(Vs) && ~isequal(size(Vp),size(Vs))
    error('Vp 与 Vs 的矩阵尺寸不同。');
end
if isempty(Vp), A = Vs; else, A = Vp; end
if isempty(A) || isscalar(A) || ndims(A)>3
    error('需要一维、二维或三维速度数据，单个点无法构成模型。');
end
if ~isfield(R,'depth_reference'), R.depth_reference = 'source_native'; end
if numel(R.axis_order)>3 || numel(unique(R.axis_order))~=numel(R.axis_order)
    error('坐标轴数量或名称有误。');
end
if isfield(R,'latitude_deg') && any(abs(R.latitude_deg(:))>90)
    error('纬度超出范围，请检查经纬度顺序。');
end
if isfield(R,'longitude_deg') && any(abs(R.longitude_deg(:))>180)
    error('经度超出范围，请检查经纬度顺序。');
end
n = numel(R.axis_order);
sz = size(A,1:n);
if prod(sz)~=numel(A), error('MAT 中的轴顺序与矩阵维数不一致。'); end
for k = 1:n
    key = R.axis_order{k};
    v = R.(key);
    if isempty(v) && sz(k)==1, continue; end
    if ~isnumeric(v) || ~isreal(v) || any(~isfinite(v(:)))
        error('%s 坐标无效。',key);
    end
    if isvector(v)
        if numel(v)~=sz(k) || numel(unique(v))~=sz(k)
            error('%s 的坐标数量不对或有重复节点。',key);
        end
    elseif ~strcmp(key,'depth_km') || k~=1 || ~isequal(size(v),size(A))
        error('各测点的深度与速度矩阵不匹配。');
    end
end
R.axis_order = R.axis_order(sz>1);
R.source_size = sz(sz>1);
if ~isempty(Vp), Vp = squeeze(Vp); end
if ~isempty(Vs), Vs = squeeze(Vs); end
if isfield(R,'depth_km') && ~isempty(R.depth_km)
    R.depth_km = squeeze(R.depth_km);
end
% 去掉未提供的坐标，保留有实际意义的固定位置，例如 depth_km = 5。
for field = {'unused','depth_km','latitude_deg','longitude_deg'}
    key = field{1};
    if isfield(R,key) && isempty(R.(key))
        R = rmfield(R,key);
    end
end
if isscalar(R.source_size)                 % 一维曲线统一存成列向量
    Vp = Vp(:); Vs = Vs(:);
end
end

function show_axes(R)
for k = 1:numel(R.axis_order)
    key = R.axis_order{k};
    v = R.(key);
    switch key
        case 'depth_km',      label = '深度 (km)';
        case 'latitude_deg',  label = '纬度 (°)';
        case 'longitude_deg', label = '经度 (°)';
        otherwise,            label = key;
    end
    fprintf('  %d  %s    %.10g 到 %.10g\n',k,label,min(v(:)),max(v(:)));
end
end

%% 三维模型选择全部或切片。交互输入有误时允许重新输入
function yes = is_all(args)
yes = isscalar(args) && any(strcmpi(string(args{1}),{'1','all','full'}));
end

function [id,value] = choose_slice(R,args)
id = 0; value = [];
if isempty(args)
    action = strtrim(input('1 提取全部三维数据，2 提取一个二维切片 > ','s'));
    args = {action};
end
if is_all(args), return; end
if ~any(strcmpi(string(args{1}),{'2','slice'})) || ~ismember(numel(args),[1 3])
    error('请输入 1 或 2。带参数时使用 ''all'' 或 ''slice'', ''depth'', 10。');
end
interactive = isscalar(args);
if interactive
    choice = input('固定哪个方向？请输入上方的轴编号或轴名 > ','s');
else
    choice = args{2};
end
key = lower(strtrim(char(string(choice))));
switch key
    case {'depth','dep','深度'}, key = 'depth_km';
    case {'lat','latitude','纬度'}, key = 'latitude_deg';
    case {'lon','longitude','经度'}, key = 'longitude_deg';
end
% MAT 文件若沿用了原始的 depth、lat、lon 字段名，直接匹配原名。
id = find(strcmpi(R.axis_order,key),1);
if isempty(id), id = find(strcmpi(R.axis_order,char(string(choice))),1); end
if isempty(id), id = str2double(key); end
if ~ismember(id,1:3), error('轴名不匹配，请按上方的轴编号选择。'); end

key = R.axis_order{id};
coord = R.(key);
nodes = unique(double(coord(:)));
tolerance = 1e-9;
if isa(coord,'single'), tolerance = double(eps(max(abs(coord(:)))))/2; end
if interactive && numel(nodes)<=60
    fprintf('可选的原始坐标为 %s\n',mat2str(nodes.',9));
end
while true
    if interactive
        value = str2double(input(['请输入 ' key ' 的值 > '],'s'));
    else
        value = args{3};
    end
    if ~isnumeric(value) || ~isscalar(value) || ~isreal(value) || ~isfinite(value)
        msg = '请输入一个实数。';
    else
        % 只允许浮点舍入带来的微小差别。不在节点上时不自动取最近点。
        index = find(abs(nodes-double(value))<=tolerance,1);
        if ~isempty(index)
            value = nodes(index);
            return;
        end
        below = find(nodes<value,1,'last');
        above = find(nodes>value,1,'first');
        candidates = nodes([below above]);
        msg = sprintf('%.10g 不是原始节点。附近可选 %s。',value,mat2str(candidates.',10));
    end
    if ~interactive, error('%s',msg); end
    fprintf('%s\n',msg);
end
end

function name = slice_name(name,axisName,value)
switch axisName
    case 'depth_km',      tag = sprintf('%.10gkm',value);
    case 'latitude_deg',  tag = sprintf('lat%.10g',value);
    case 'longitude_deg', tag = sprintf('lon%.10g',value);
    otherwise,            tag = sprintf('%s_%.10g',axisName,value);
end
name = [name '_' tag];
end

%% 分开保存。每个文件保留自己的速度、坐标和单位
function R = save_results(R,Vp,Vs,folder,name)
if isempty(folder), error('请指定输出目录。'); end
if ~startsWith(folder,filesep) && isempty(regexp(folder,'^[A-Za-z]:[\\/]','once'))
    folder = fullfile(pwd,folder);
end
% 同一批 Vp 和 Vs 使用相同编号，避免覆盖已有文件。
base = name;
number = 1;
while true
    pFile = fullfile(folder,'Vp',[name '_Vp.mat']);
    sFile = fullfile(folder,'Vs',[name '_Vs.mat']);
    if ~isfile(pFile) && ~isfile(sFile) && ~isfolder(pFile) && ~isfolder(sFile)
        break;
    end
    number = number+1;
    name = sprintf('%s_%02d',base,number);
end

% 先复制坐标信息。写 P 波时不放入 Vs，写 S 波时不放入 Vp。
pKey = 'Vp'; sKey = 'Vs';
if strcmp(R.velocity_unit,'km/s')
    pKey = 'Vp_km_s'; sKey = 'Vs_km_s';
end
meta = R;
R.velocity_fields = {};
if ~isempty(Vp)
    write_wave(pFile,meta,'Vp',pKey,Vp);
    R.(pKey) = Vp;
    R.velocity_fields{end+1} = pKey;
    R.saved_files.Vp = pFile;
end
if ~isempty(Vs)
    write_wave(sFile,meta,'Vs',sKey,Vs);
    R.(sKey) = Vs;
    R.velocity_fields{end+1} = sKey;
    R.saved_files.Vs = sFile;
end
end

function write_wave(file,R,wave,key,V)
folder = fileparts(file);
if ~isfolder(folder), mkdir(folder); end
if isfile(file), error('已存在同名文件，请重新运行。'); end
% 大体积矩阵用 v7.3，普通数据保持 v7，便于其他软件读取。
info = whos('V');
version = '-v7';
if info.bytes>=2^30, version = '-v7.3'; end
R.wave_type = wave;
R.velocity_fields = {key};
R.(key) = V;
if strcmp(wave,'Vp')
    Vp = V;
    save(file,'Vp','R',version);
else
    Vs = V;
    save(file,'Vs','R',version);
end
fprintf('%s 已保存到 %s\n',wave,file);
end
