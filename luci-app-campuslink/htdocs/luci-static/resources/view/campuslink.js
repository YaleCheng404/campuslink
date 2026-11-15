'use strict';
'require view';
'require form';
'require poll';
'require rpc';
'require ui';
'require tools.widgets as widgets';

var readStatus = rpc.declare({ object: 'campuslink', method: 'status', reject: true });
var readLogs = rpc.declare({ object: 'campuslink', method: 'logs', reject: true });
var runCheck = rpc.declare({ object: 'campuslink', method: 'check', reject: true });
var runAuth = rpc.declare({ object: 'campuslink', method: 'authenticate', reject: true });

var networkLabels = {
    unchecked: '未检测',
    interface_down: '上联未就绪或没有对应设备',
    ssid_mismatch: 'SSID 不匹配或无法读取',
    invalid_config: '配置无效',
    offline: '探测未返回 HTTP 204',
    online: '已联网'
};

var authLabels = {
    none: '尚未认证',
    authenticating: '认证中',
    succeeded: '认证成功',
    request_failed: 'Portal 请求失败',
    rejected: 'Portal 未确认登录成功',
    accepted_offline: 'Portal 已接受认证，联网检查未通过',
    interrupted: '本次认证已中断'
};

var actionLabels = {
    accepted: '已受理，结果将在本页更新。',
    busy: '正在执行检测或认证，请稍后再试。',
    legacy: '请先卸载旧版 CampusLink 脚本，再启用服务。',
    disabled: '请先启用服务并保存应用。',
    stopped: '服务当前未运行。',
    error: '无法启动检测，请查看系统日志。'
};

function withTime(label, epoch) {
    return epoch > 0 ? label + '（' + new Date(epoch * 1000).toLocaleString() + '）' : label;
}

function validateUrl(sectionId, value) {
    if (!/^https?:\/\//.test(value) || /[\s\x00-\x1f\x7f#\\]/.test(value))
        return '请输入完整的 HTTP 或 HTTPS 地址。';
    try {
        var parsed = new URL(value);
        var authority = value.split(/[/?]/)[2];
        if (authority && parsed.hostname && !parsed.username && !parsed.password &&
            authority.indexOf('@') === -1)
            return true;
    } catch (err) {
        return '请输入完整的 HTTP 或 HTTPS 地址。';
    }
    return '请输入不含用户名和密码的 HTTP 或 HTTPS 地址。';
}

return view.extend({
    load: function() {
        return Promise.all([
            readStatus().catch(function() { return null; }),
            readLogs().catch(function() { return null; })
        ]);
    },

    render: function(data) {
        var m = new form.Map('campuslink', 'CampusLink 校园网认证',
            '先将路由器的无线中继接入校园网，再填写账号和密码。');
        var s = m.section(form.NamedSection, 'main', 'campuslink');
        s.tab('basic', '基本设置');
        s.tab('advanced', '高级设置');

        var enabled = s.taboption('basic', form.Flag, 'enabled', '启用服务');
        enabled.rmempty = false;

        function validateCredential(sectionId, value) {
            if (/[\r\n]/.test(value || ''))
                return '请使用单行内容。';
            return !!value || enabled.formvalue(sectionId) !== '1' || '启用服务时必填。';
        }

        var username = s.taboption('basic', form.Value, 'username', '校园网账号');
        username.validate = validateCredential;
        var password = s.taboption('basic', form.Value, 'password', '校园网密码');
        password.password = true;
        password.validate = validateCredential;

        var uplink = s.taboption('basic', widgets.NetworkSelect, 'uplink', '上联接口');
        uplink.rmempty = false;
        uplink.nocreate = true;
        uplink.default = 'wwan';

        var ssid = s.taboption('basic', form.Value, 'expected_ssid', '目标 SSID');
        ssid.rmempty = false;
        ssid.validate = function(sectionId, value) {
            return value && new TextEncoder().encode(value).length <= 32 && !/[\r\n]/.test(value) ||
                '请填写 1 至 32 字节的 SSID。';
        };

        [
            ['login_url', '认证地址', '默认 Portal 使用 HTTP GET，账号和密码在校园网链路上为明文。'],
            ['probe_url', '主探测地址'],
            ['probe_fallback_url', '备用探测地址']
        ].forEach(function(field) {
            var option = s.taboption('advanced', form.Value, field[0], field[1], field[2]);
            option.rmempty = false;
            option.validate = validateUrl;
        });
        var interval = s.taboption('advanced', form.Value, 'check_interval', '检测间隔（秒）');
        interval.datatype = 'and(uinteger,range(60,86400))';
        interval.rmempty = false;

        // Validate across fields even when LuCI skips validation of an empty optional input.
        var parse = m.parse;
        m.parse = function() {
            if (enabled.formvalue('main') === '1' &&
                (!username.formvalue('main') || !password.formvalue('main')))
                return Promise.reject(new Error('启用服务前，请填写校园网账号和密码。'));
            return parse.call(this);
        };

        var service = E('dd');
        var uplinkStatus = E('dd');
        var connection = E('dd');
        var lastAuth = E('dd');
        var feedback = E('p', { 'role': 'status', 'aria-live': 'polite' });
        var logs = E('pre', { 'style': 'max-height: 18em; overflow: auto; white-space: pre-wrap' });
        var checkButton = E('button', { 'class': 'cbi-button cbi-button-action', 'type': 'button' }, '立即检测');
        var forceButton = E('button', { 'class': 'cbi-button cbi-button-action', 'type': 'button' }, '强制认证');
        var refreshButton = E('button', { 'class': 'cbi-button', 'type': 'button' }, '刷新日志');
        var submitting = false;

        function updateStatus(status) {
            var label = status ? (status.running ? '运行中' : (status.enabled ? '已启用，服务未运行' : '已停用')) : '无法读取服务状态';
            if (status && status.legacy)
                label = actionLabels.legacy;
            if (status && status.busy)
                label += '（检测或认证中）';
            service.textContent = label;
            uplinkStatus.textContent = !status ? '—' : status.link === 'matched'
                ? '接口已就绪，SSID 匹配' : networkLabels[status.link] || '未检测';
            connection.textContent = status ? withTime(networkLabels[status.network] || '未检测', status.check_at) : '—';
            lastAuth.textContent = status ? withTime(authLabels[status.auth] || '尚未认证', status.auth_at) : '—';
            checkButton.disabled = forceButton.disabled = m.readonly || submitting ||
                !status || !status.enabled || !status.running || !!status.busy || !!status.legacy;
        }

        function updateLogs(result) {
            logs.textContent = result ? result.text || '暂无日志' : '无法读取日志';
        }

        function refreshStatus() {
            return readStatus().then(updateStatus, function() { updateStatus(null); });
        }

        function refreshLogs() {
            return readLogs().then(updateLogs, function() { updateLogs(null); });
        }

        function submit(action) {
            submitting = true;
            checkButton.disabled = forceButton.disabled = true;
            return action().then(function(result) {
                feedback.textContent = actionLabels[result.result] || actionLabels.error;
            }, function() {
                feedback.textContent = '无法提交操作，请检查服务及当前会话权限。';
            }).then(function() {
                submitting = false;
                return refreshStatus();
            });
        }

        checkButton.addEventListener('click', function() { return submit(runCheck); });
        forceButton.addEventListener('click', function() {
            ui.showModal('强制认证', [
                E('p', {}, '即使当前已联网，也会向已保存的 Portal 地址提交一次认证。'),
                E('div', { 'class': 'right' }, [
                    E('button', { 'class': 'btn', 'click': ui.hideModal }, '取消'),
                    ' ',
                    E('button', { 'class': 'btn cbi-button-action', 'click': function() {
                        ui.hideModal();
                        return submit(runAuth);
                    } }, '提交认证')
                ])
            ]);
        });
        refreshButton.addEventListener('click', refreshLogs);

        return m.render().then(function(formNode) {
            updateStatus(data[0]);
            updateLogs(data[1]);
            poll.add(refreshStatus, 5);
            return E('div', {}, [
                formNode,
                E('div', { 'class': 'cbi-section' }, [
                    E('h3', {}, '状态与日志'),
                    E('dl', {}, [
                        E('dt', {}, '服务状态'), service,
                        E('dt', {}, '上联与 SSID'), uplinkStatus,
                        E('dt', {}, '最近联网检查'), connection,
                        E('dt', {}, '最近认证'), lastAuth
                    ]),
                    E('p', {}, '操作使用已经保存并应用的配置。'),
                    E('div', {}, [checkButton, ' ', forceButton, ' ', refreshButton]),
                    feedback,
                    logs
                ])
            ]);
        });
    }
});
