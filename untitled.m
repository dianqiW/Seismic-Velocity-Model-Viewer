function result = extract_longmenshan_velocity(mode, geometry, depth_km, data_dir, model_ids)
%EXTRACT_LONGMENSHAN_VELOCITY 提取龙门山模型的 P 波和 S 波速度，单位 km/s。
% 坐标顺序为 [经度 纬度]，深度以 km 为单位，采用各文件的原始深度基准。
%
% result = extract_longmenshan_velocity()  % 示例点，读取目录中的全部模型
% result = extract_longmenshan_velocity('point', [103.5 31.0], 0:2:30)
% result = extract_longmenshan_velocity('section', [102.8 31.2; 104.5 30.4], 0:2:40)
% result = extract_longmenshan_velocity('grid', {103:0.25:105, 30:0.25:33}, 5:5:30)
% extract_longmenshan_velocity('selftest')  % 用当前目录配置下的 8 个版本做数值自检
% 第四个参数可指定数据目录，第五个参数可指定模型 ID（字符串或元胞数组）。
% 点和剖面数组顺序为 [深度, 位置]，区域网格为 [深度, 纬度, 经度]。
% models 的字段名是模型 ID。缺测、超出覆盖以及没有提供的波型使用 NaN。
% depth_reference 为 sea_level（海平面）、ground_surface（地表）或
% source_native（保留原文件基准，未确认零点），不同基准间不自动换算。

    if nargin < 1 || isempty(mode)
        mode = 'point';
    end
    if nargin < 2 || isempty(geometry)
        geometry = [103.5, 31.0];
    end
    if nargin < 3 || isempty(depth_km)
        depth_km = (0:2:30).';
    end
    if nargin < 4 || isempty(data_dir)
        home_dir = getenv('HOME');
        if isempty(home_dir)
            home_dir = getenv('USERPROFILE');
        end
        data_dir = fullfile(home_dir, '龙门山');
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
        model = load_model(filename, sources{i, 3});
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

function model = load_model(filename, kind)
    switch kind
        case 'cses'
            raw = numeric_file(filename, 1, false);
            assert(numel(raw) >= 3, 'CSES 文件缺少网格尺寸。');
            dim = raw(1:3);
            assert(all(isfinite(dim) & dim == fix(dim) & dim >= 2), 'CSES 文件的网格尺寸有误。');
            nlat = dim(1);
            nlon = dim(2);
            nz = dim(3);
            n = prod(dim);
            first = 4 + sum(dim);
            assert(numel(raw) == first - 1 + 2*n, 'CSES 文件的速度数据数量与文件头不匹配。');
            model.lat = raw(4:3+nlat);
            model.lon = raw(4+nlat:3+nlat+nlon);
            model.z = raw(4+nlat+nlon:first-1);
            % 文件中深度索引最快，随后是经度，最后是纬度。
            model.vp = permute(reshape(raw(first:first+n-1), [nz, nlon, nlat]), [1, 3, 2]);
            model.vs = permute(reshape(raw(first+n:end), [nz, nlon, nlat]), [1, 3, 2]);
        case 'lms'
            raw = numeric_file(filename, 6, true);
            model = make_volume(raw(:, [2 1 3 4]), false);
        case 'mod'
            raw = read_mod_folder(filename);
            model = make_volume(raw, false);
        otherwise
            raw = numeric_file(filename, 5, true);
            model = make_volume(raw, strcmp(kind, 'terrain'));
    end
    if any(~isfinite([model.lon(:); model.lat(:)])) || any(diff(model.lon) <= 0) || ...
            any(diff(model.lat) <= 0) || numel(model.lon) < 2 || numel(model.lat) < 2
        error('Longmenshan:InvalidAxes', '模型的经纬度网格有误：%s。', filename);
    end
    if size(model.z, 1) < 2 || any(~isfinite(model.z(:))) || any(any(diff(model.z, 1, 1) <= 0))
        error('Longmenshan:InvalidDepth', '模型的深度节点缺失、重复或未按深度递增：%s。', filename);
    end
    model.vp(~isfinite(model.vp) | model.vp <= 0) = NaN;
    model.vs(~isfinite(model.vs) | model.vs <= 0) = NaN;
end

function values = numeric_file(filename, ncolumns, allow_header)
    file = fopen(filename, 'rt');
    if file < 0
        error('Longmenshan:CannotOpen', '无法读取 %s。', filename);
    end
    close_file = onCleanup(@() fclose(file));
    if allow_header
        line = fgetl(file);
        % 只跳过已知表头，避免把损坏的首条记录当成表头丢掉。
        if ~ischar(line) || isempty(regexpi(strtrim(line), '^(#\s*lat/|lon\s+lat\s+dep)', 'once'))
            frewind(file);
        end
    end
    [values, count] = fscanf(file, '%f', [ncolumns, Inf]);
    rest = fread(file, Inf, '*char').';
    if count == 0 || mod(count, ncolumns) ~= 0 || ~isempty(strtrim(rest))
        error('Longmenshan:UnreadableData', '数据不符合预期的数值格式：%s。', filename);
    end
    values = values.';
end

function raw = read_mod_folder(folder)
    files = dir(fullfile(folder, '*.mod'));
    files = files(~[files.isdir] & ~startsWith({files.name}, '.'));
    records = cell(numel(files), 1);
    for i = 1:numel(files)
        [~, stem] = fileparts(files(i).name);
        parts = strsplit(stem, '_', 'CollapseDelimiters', false);
        xy = str2double(parts);
        if numel(xy) ~= 2 || ~isreal(xy) || any(~isfinite(xy))
            error('Longmenshan:InvalidModName', '无法从文件名 %s 读取经纬度。', files(i).name);
        end
        profile = numeric_file(fullfile(folder, files(i).name), 2, false);
        % 文件名提供经、纬度。文件内两列是深度和 Vs。
        records{i} = [repmat(xy(:).', size(profile, 1), 1), profile(:, 1), ...
                      nan(size(profile, 1), 1), profile(:, 2)];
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
    r = extract_longmenshan_velocity('point', xy, z, data_dir, sources(:, 1));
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
    s = extract_longmenshan_velocity('section', [103.5 31; 103.75 31.25], 9, data_dir, 'CSES_VM1_0');
    m = s.models.CSES_VM1_0;
    assert(isequal(size(m.Vp_km_s), [1, 101]) && all(diff(s.distance_km) > 0) && ...
        abs(m.Vp_km_s(51) - 6.007875) < tol && abs(m.Vs_km_s(51) - 3.48925) < tol, ...
        'Longmenshan:SectionTest', '剖面中点速度、尺寸或距离自检失败。');

    % 非方形网格和倒序深度可检出维度对调和深度顺序错误。
    g = extract_longmenshan_velocity('grid', {[103.5 103.75 104], [31 31.25]}, [10 8], data_dir, 'CSES_VM1_0');
    m = g.models.CSES_VM1_0;
    assert(isequal(size(m.Vp_km_s), [2, 2, 3]) && ...
        abs(m.Vp_km_s(1, 2, 3) - 5.890) < tol && abs(m.Vs_km_s(2, 1, 2) - 3.302) < tol, ...
        'Longmenshan:GridTest', '网格尺寸或深度、纬度、经度顺序自检失败。');
    report = struct('passed', true, 'model_count', size(sources, 1), 'point_checks', size(cases, 1));
    fprintf('自检通过。已检查 %d 个模型版本、%d 组点值、1 条剖面和 1 个三维网格。\n', ...
        report.model_count, report.point_checks);
end