%% 1. 平时只改下面这个数字，然后点“运行”
depth = 5;  % 单位 km。海平面是 0，向下为正，向上为负。

%% 2. 读取 CSES 文件中的坐标和速度
file = '/home/user/研一/12月/龙门山/CSES_VM1.0.txt';
if ~isfile(file)
    [name, folder] = uigetfile('CSES_VM1.0.txt','选择 CSES 速度模型');
    if isequal(name,0), return; end
    file = fullfile(folder,name);
end

fid = fopen(file,'rt');
assert(fid >= 0,'文件打不开，请检查路径。');
n = fscanf(fid,'%d',3);          % 首行的三个数依次是纬度、经度、深度点数
lat = fscanf(fid,'%f',n(1));     % 57 个纬度
lon = fscanf(fid,'%f',n(2));     % 39 个经度
z   = fscanf(fid,'%f',n(3));     % 47 个深度，从 -6 到 120 km

% 每列是一个位置从浅到深的速度。先读完 P 波，再读 S 波。
shape = [numel(z), numel(lon)*numel(lat)];
[P, countP] = fscanf(fid,'%f',shape);
[S, countS] = fscanf(fid,'%f',shape);
fclose(fid);
assert(countP == prod(shape) && countS == prod(shape),'速度数据不完整。');

%% 3. 提取水平切片。这四行是核心。
assert(isscalar(depth) && depth >= min(z) && depth <= max(z), '深度超出模型范围。');
p = interp1(z, P, depth, 'linear');   % 取每个位置的 P 波速度
s = interp1(z, S, depth, 'linear');   % 取每个位置的 S 波速度
% 文件中经度变化较快，先按经度排，再转置成“行是纬度、列是经度”。
Vp = reshape(p, numel(lon), numel(lat)).';
Vs = reshape(s, numel(lon), numel(lat)).';

%% 4. 成图并分别保存。下面的辅助函数一般不用改。
fig = figure('Color','w','Position',[80 60 940 780]);
tiledlayout(1,2,'TileSpacing','compact');
draw_map(lon,lat,Vp,'P 波速度 Vp');
draw_map(lon,lat,Vs,'S 波速度 Vs');
sgtitle(sprintf('CSES VM1.0   水平切片   深度 %g km（海平面为 0）',depth));
save_results(file,depth,lat,lon,Vp,Vs,fig);

%% 辅助函数：画一张速度图，灰色表示缺测
function draw_map(lon,lat,V,name)
    ax = nexttile;
    imagesc(ax,lon,lat,V,'AlphaData',double(isfinite(V)));
    ax.YDir = 'normal';                 % 北在上，东在右
    ax.Color = [0.9 0.9 0.9];
    daspect(ax,[1/cosd(mean(lat)) 1 1]);
    colormap(ax,flipud(turbo(256)));    % 红色低速，蓝色高速
    colorbar(ax,'southoutside');
    xlabel(ax,'经度 (°E)'); ylabel(ax,'纬度 (°N)');
    title(ax,[name '  (km/s)']);
end

%% 辅助函数：分开保存两种速度，同时保留坐标，方便用原来的绘图程序打开
function save_results(file,depth,lat,lon,Vp,Vs,fig)
    root = fileparts(file);
    for folder = {'Vp','Vs','figures'}
        path = fullfile(root,folder{1});
        if ~isfolder(path), mkdir(path); end
    end
    % 三个文件使用相同编号，重复运行不会覆盖之前的结果。
    stem = sprintf('CSES_%gkm',depth);
    tag = stem;
    k = 1;
    while true
        pFile = fullfile(root,'Vp',[tag '_Vp.mat']);
        sFile = fullfile(root,'Vs',[tag '_Vs.mat']);
        imageFile = fullfile(root,'figures',[tag '_Vp_Vs.png']);
        if ~isfile(pFile) && ~isfile(sFile) && ~isfile(imageFile), break; end
        k = k + 1;
        tag = sprintf('%s_%02d',stem,k);
    end

    R.source_file = file;
    R.latitude_deg = lat;
    R.longitude_deg = lon;
    R.depth_km = depth;
    R.depth_reference = 'sea_level';
    R.axis_order = {'latitude_deg','longitude_deg'};
    R.dimension = 2;
    R.velocity_unit = 'km/s';
    coordinates = R;

    R.Vp_km_s = Vp;
    R.wave_type = 'Vp';
    R.velocity_fields = {'Vp_km_s'};
    save(pFile,'Vp','lat','lon','depth','R');

    R = coordinates;  % 只保留坐标信息，避免把 Vp 一起写进 S 波文件
    R.Vs_km_s = Vs;
    R.wave_type = 'Vs';
    R.velocity_fields = {'Vs_km_s'};
    save(sFile,'Vs','lat','lon','depth','R');

    exportgraphics(fig,imageFile,'Resolution',300);
    fprintf('P 波文件  %s\nS 波文件  %s\n速度图    %s\n',pFile,sFile,imageFile);
end
