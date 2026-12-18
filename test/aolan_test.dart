import 'package:flutter_test/flutter_test.dart';

import 'package:xingli/core/config/campus_config.dart';
import 'package:xingli/core/logging/diagnostic_redactor.dart';
import 'package:xingli/mini_apps/aolan/aolan_evaluation.dart';
import 'package:xingli/mini_apps/aolan/aolan_models.dart';
import 'package:xingli/mini_apps/aolan/aolan_parser.dart';

void main() {
  final base = 'http://${CampusHosts.aolan}/';

  group('奥蓝登录页解析', () {
    test('提取隐藏字段、表单地址与验证码地址，且不把账号密码输入当隐藏字段', () {
      const html = '''
<html><body onload="load1()">
<form name="form1" method="post" action="./LOGIN.ASPX" id="form1">
<input type="hidden" name="__VIEWSTATE" value="vs-token" />
<input type="hidden" name="__VIEWSTATEGENERATOR" value="C2EE9ABB" />
<input name="userbh" type="text" id="userbh" value="old" />
<input type="password" id="pas1s" />
<textarea name="vcode" id="vcode"></textarea>
<img id="Image1" src="/Vcode.ASPX" border="0" />
<input name="cw" type="hidden" id="cw" />
<input name="xzbz" type="hidden" id="xzbz" />
<input name="pas2s" type="hidden" id="pas2s" />
<input name="yxdm" type="hidden" id="yxdm" value="10300" />
</form>
<script>
function load1(){
  if (form1.cw.value>""){ alert(form1.cw.value); }
  if (form1.userbh.value==""){ alert("无效用户名"); }
  if (form1.vcode.value==""){ alert("无效验证码"); }
  if (form1.yxdm.value=="10958"){ form1.pas2s.value = form1.pas1s.value; }
  else { form1.pas2s.value = faultylabs.MD5(form1.pas1s.value); }
}
</script>
</body></html>
''';
      final page = parseAolanLoginPage(html);
      expect(page.formAction, './LOGIN.ASPX');
      expect(page.captchaSrc, '/Vcode.ASPX');
      expect(page.fields['__VIEWSTATE'], 'vs-token');
      expect(page.fields['__VIEWSTATEGENERATOR'], 'C2EE9ABB');
      expect(page.fields['yxdm'], '10300');
      expect(page.fields.containsKey('userbh'), isFalse);
      expect(page.fields.containsKey('pas1s'), isFalse);
      expect(page.fields.containsKey('vcode'), isFalse);
      expect(isAolanLoginHtml(html), isTrue);
    });

    test('识别移动 UA 返回的手机登录跳转页，普通登录页不误判', () {
      const redirectHtml = '''
<html><body>
<script language="javascript">location="/Mobile/login.aspx";</script>
</body></html>
''';
      expect(aolanLoginPageRedirect(redirectHtml), '/Mobile/login.aspx');
      expect(parseAolanLoginPage(redirectHtml).captchaSrc, isNull);
      expect(
        aolanLoginPageRedirect(
          '<meta http-equiv="refresh" content="0;url=/Mobile/login.aspx" />',
        ),
        '/Mobile/login.aspx',
      );
      expect(
        aolanLoginPageRedirect(
          '<form><img id="Image1" src="/Vcode.ASPX" /></form>',
        ),
        isNull,
      );
      expect(
        aolanLoginPageRedirect(
          '<script>alert("无效验证码"); if (form1.userbh.value==""){}</script>',
        ),
        isNull,
      );
      expect(
        aolanLoginPageRedirect('<script>location="default.aspx";</script>'),
        isNull,
      );
    });

    test('错误提示读取 cw/wlogin，忽略静态脚本提示与强制改密提示', () {
      expect(
        extractAolanLoginError(
          '<input type="hidden" name="cw" value="密码错误，请重新输入" />',
        ),
        '密码错误，请重新输入',
      );
      expect(
        extractAolanLoginError('''
<script>
alert("无效用户名");
alert("无效验证码");
alert("您的密码为初始密码，请重新设置密码");
</script>
<span id="wlogin"></span>
'''),
        isNull,
      );
      expect(
        extractAolanLoginError('<script>alert("账号已被锁定，请联系管理员");</script>'),
        '账号已被锁定，请联系管理员',
      );
    });

    test('登录后页面识别', () {
      expect(
        isAolanAuthenticatedPage(
          '<html><body>欢迎你: 同学 <a href="logout.aspx">注销链接</a>'
          '<a href="/message/default.aspx">信息汇总</a></body></html>',
          uri: Uri.parse(base),
        ),
        isTrue,
      );
      expect(
        isAolanAuthenticatedPage(
          '<form><input name="userbh" /><img src="/Vcode.ASPX" /></form>',
          uri: Uri.parse('${base}login.aspx'),
        ),
        isFalse,
      );
    });
  });

  group('奥蓝信息汇总解析', () {
    test('解析公告列表、分类、年度、分页与详情链接', () {
      const html = '''
<html><body>
<form>
<input type="hidden" name="__VIEWSTATE" value="state" />
<input type="hidden" name="ym" value="2" />
<input type="hidden" name="y_cxy" value="最新信息" />
<input type="hidden" name="xzbz" value="1" />
<select name="year_xz">
  <option value="2026" selected="selected">2026</option>
  <option value="2025">2025</option>
</select>
<a href='javascript:xzdm("","","","最新信息")'>最新信息</a>
<a href='javascript:xzdm("","1","0001","教育管理            ")'>教育管理</a>
<a href="default.aspx?y_cxy=%E6%9C%80%E6%96%B0%E4%BF%A1%E6%81%AF">最新信息</a>
<a href="#" onclick="__doPostBack('ctl00\$btnNext','')">下一页</a>
<span id="PageCount">4</span>
<div>共 100 条</div>
<table>
<tr><td><a onclick="xzdm('123', '关于期末考试安排的通知', '', '')">关于期末考试安排的通知</a></td><td>学生处</td><td>2026-12-01</td></tr>
<tr><td><a href="../cxyxs.aspx?id=456">第二条公告</a></td><td>2026-11-30</td></tr>
</table>
</form>
</body></html>
''';
      final page = parseAolanAnnouncementList(
        html,
        requestUrl: Uri.parse('${base}message/default.aspx'),
      );
      expect(page.items, hasLength(2));
      expect(page.items.first.title, '关于期末考试安排的通知');
      expect(page.items.first.date, '2026-12-01');
      expect(page.items.first.detailUrl, '${base}cxyxs.aspx?id=123&year=2026');
      expect(page.items.last.detailUrl, contains('/cxyxs.aspx?id=456'));
      expect(page.items.last.detailUrl, isNot(contains('/message/cxyxs.aspx')));
      expect(page.categories.map((c) => c.label), contains('最新信息'));
      final education = page.categories.firstWhere((c) => c.label == '教育管理');
      expect(education.xzdm, isTrue);
      expect(education.yXdm, '');
      expect(education.yYhdj, '1');
      expect(education.yStfldm, '0001');
      expect(page.years, ['2026', '2025']);
      expect(page.selectedYear, '2026');
      expect(page.page, 2);
      expect(page.totalPages, 4);
      expect(page.totalCount, 100);
      expect(page.nextTarget, r'ctl00$btnNext');
      expect(page.hasNext, isTrue);
      expect(page.hasPrev, isTrue);
    });

    test('公告详情解析标题、时间、正文与附件', () {
      const html = '''
<html><body>
<table>
<tr><td><span id="bt">关于期末考试安排的通知</span></td></tr>
<tr><td>发布时间：2026-12-01 10:00</td></tr>
<tr><td><div>第一段正文<br/>第二行内容</div></td></tr>
<tr><td>
  <table id="MyDataList">
    <tr><td><a onclick="down2('附件一.pdf')">附件一.pdf</a></td></tr>
    <tr><td><span onclick="down2('报名表.docx')"></span></td></tr>
  </table>
</td></tr>
</table>
</body></html>
''';
      final detail = parseAolanAnnouncementDetail(
        html,
        requestUrl: Uri.parse('${base}cxyxs.aspx?id=123&year=2026'),
      );
      expect(detail.title, '关于期末考试安排的通知');
      expect(detail.publishTime, '2026-12-01 10:00');
      expect(detail.body, contains('第一段正文'));
      expect(detail.body, contains('第二行内容'));
      expect(detail.body, isNot(contains('附件一.pdf')));
      expect(
        detail.attachments.map((attachment) => attachment.name),
        containsAll(['附件一.pdf', '报名表.docx']),
      );
    });

    test('公告详情优先读取 tjsj 时间与 nr 正文，不混入页面其他信息', () {
      const html = '''
<html><body>
<span id="bt">关于期末考试安排的通知</span>
<span id="tjsj">2026-11-19</span>
<span id="dw">学生处</span>
<span id="ydcs">37</span>
<span id="nr"><p>第一段正文</p><p>第二段正文</p></span>
<table id="MyDataList"><tr><td><a onclick="down2('通知.pdf')">通知.pdf</a></td></tr></table>
</body></html>
''';
      final detail = parseAolanAnnouncementDetail(
        html,
        requestUrl: Uri.parse('${base}cxyxs.aspx?id=106&year=2026'),
      );
      expect(detail.title, '关于期末考试安排的通知');
      expect(detail.publishTime, '2026-11-19');
      expect(detail.body, contains('第一段正文'));
      expect(detail.body, contains('第二段正文'));
      expect(detail.body, isNot(contains('学生处')));
      expect(detail.body, isNot(contains('37')));
      expect(detail.attachments.map((attachment) => attachment.name), [
        '通知.pdf',
      ]);
      expect(
        detail.attachments.single.downloadUrl,
        '${base}aldfdnf.aspx?lx=st&ylx=2026&file=%E9%80%9A%E7%9F%A5.pdf',
      );
    });

    test('公告附件保留原始百分号编码，不二次编码', () {
      const html = '''
<html><body>
<span id="bt">测试公告</span>
<span id="tjsj">2026-12-01</span>
<span id="nr"><p>正文</p></span>
<table id="MyDataList"><tr><td>
<a onclick="down2('2026%E5%B9%B4%E6%B5%8B%E8%AF%95%E6%96%87%E6%A1%A3.pdf')"></a>
</td></tr></table>
</body></html>
''';
      final detail = parseAolanAnnouncementDetail(
        html,
        requestUrl: Uri.parse('${base}cxyxs.aspx?id=200'),
      );
      final attachment = detail.attachments.single;
      expect(attachment.name, '2026年测试文档.pdf');
      expect(
        attachment.downloadUrl,
        '${base}aldfdnf.aspx?lx=st&ylx=2026&file=2026%E5%B9%B4%E6%B5%8B%E8%AF%95%E6%96%87%E6%A1%A3.pdf',
      );
      expect(attachment.canDownload, isTrue);
      expect(attachment.isArchive, isFalse);
    });

    test('公告附件缺少年度时不可下载，直链与压缩包识别正确', () {
      const directHtml = '''
<html><body>
<span id="bt">测试公告</span>
<span id="nr"><p>正文</p></span>
<table id="MyDataList">
  <tr><td><a href="/upload/2026/sample.zip">材料.zip</a></td></tr>
  <tr><td><a href="javascript:void(0)" onclick="down2('说明.docx')">说明.docx</a></td></tr>
</table>
</body></html>
''';
      final detail = parseAolanAnnouncementDetail(
        directHtml,
        requestUrl: Uri.parse('${base}cxyxs.aspx?id=201'),
      );
      expect(detail.attachments, hasLength(2));
      final archive = detail.attachments.first;
      expect(archive.name, '材料.zip');
      expect(archive.isArchive, isTrue);
      expect(archive.downloadUrl, '${base}upload/2026/sample.zip');
      final document = detail.attachments.last;
      expect(document.name, '说明.docx');
      expect(document.canDownload, isFalse);

      expect(isAolanArchiveName('材料.ZIP'), isTrue);
      expect(isAolanArchiveName('演示.mp4'), isFalse);
      expect(isAolanArchiveName('说明.pdf'), isFalse);
    });

    test('首页我的消息解析标题、审批意见与时间', () {
      const html = '''
<html><body>
<div onclick="xzdm('0','学生请假 辅导员审批意见:同意','','2026-12-01 09:30','mess_km')">学生请假</div>
<div onclick="xzdm('9','其他通知','','2026-12-01','other_km')">其他通知</div>
<div onclick="xzdm('0','节假日去向 辅导员审批意见:请按时返校','','2026-11-28 16:00','mess_km')"></div>
</body></html>
''';
      final messages = parseAolanMessages(html);
      expect(messages, hasLength(2));
      expect(messages.first.title, '学生请假');
      expect(messages.first.opinion, '同意');
      expect(messages.first.time, '2026-12-01 09:30');
      expect(messages.last.title, '节假日去向');
      expect(messages.last.opinion, '请按时返校');
    });
  });

  group('奥蓝手机版页面解析', () {
    test('学生证字段与照片地址', () {
      const html = '''
<html><body>
<span id="xdm">人工智能学院</span>
<span id="bjhm">2023级软件工程1班</span>
<span id="xh">202512340001</span>
<span id="xm">测试同学</span>
<span id="sshm">东苑1栋101</span>
<img id="Image1" src="/tpxs_st.aspx?id=1" />
</body></html>
''';
      final card = parseAolanStudentCard(
        html,
        requestUrl: Uri.parse('${base}mobile/dzxsz.aspx'),
      );
      expect(card.college, '人工智能学院');
      expect(card.className, '2023级软件工程1班');
      expect(card.studentId, '202512340001');
      expect(card.name, '测试同学');
      expect(card.dorm, '东苑1栋101');
      expect(card.photoUrl, '${base}tpxs_st.aspx?id=1');
    });

    test('只读表单解析项目、原值与申报值', () {
      const html = '''
<html><body>
<table>
<tr id="sfybddm_xs2"><td><table>
  <tr><td>项目：</td><td>是否已报到</td></tr>
  <tr><td>原值：</td><td>是</td></tr>
  <tr><td>申报值：</td><td><input type="text" readonly value="是" /><input type="hidden" name="sfybddm" value="1" /></td></tr>
</table></td></tr>
<tr id="fdyspyj_xs2"><td><table>
  <tr><td>项目：</td><td>辅导员审批意见</td></tr>
  <tr><td>原值：</td><td>同意</td></tr>
  <tr><td>申报值：</td><td><input type="text" readonly value="" /></td></tr>
</table></td></tr>
<tr id="yxspyjdm_xs2"><td><table>
  <tr><td>项目：</td><td>学院审批意见</td></tr>
  <tr><td>状态值：</td><td><input type="text" readonly value="已审核" /><input type="hidden" name="yxspyjdm" value="1" /></td></tr>
</table></td></tr>
</table>
</body></html>
''';
      final page = parseAolanFormPage(
        html,
        requestUrl: Uri.parse(
          '${base}mobile/rsbulid/r_3_3_st_jjrqx.aspx?mobbz=1',
        ),
        fallbackTitle: '节假日去向',
      );
      expect(page.available, isTrue);
      expect(page.title, '节假日去向');
      expect(page.fields, hasLength(3));
      final first = page.fields.first;
      expect(first.key, 'sfybddm');
      expect(first.label, '是否已报到');
      expect(first.originalValue, '是');
      expect(first.declaredValue, '是');
      final second = page.fields[1];
      expect(second.key, 'fdyspyj');
      expect(second.label, '辅导员审批意见');
      expect(second.originalValue, '同意');
      expect(second.declaredValue, isEmpty);
      expect(second.displayValue, '同意');
      final third = page.fields.last;
      expect(third.key, 'yxspyjdm');
      expect(third.label, '学院审批意见');
      expect(third.declaredValue, '已审核');
    });

    test('岗位应聘页面保留岗位招聘表前 13 列并丢弃操作列', () {
      final html = '''
<html><body>
<table id="MyDataGrid_xj">
  <tr><td>学院</td><td>用工科室</td><td>岗位名称</td><td>岗位性质</td><td>学生处工酬标准</td><td>用工单位工酬标准</td><td>工酬标准</td><td>岗位数</td><td>工时/岗</td><td>总共时</td><td>拟用工人数</td><td>申报</td><td>已批准</td><td></td><td></td></tr>
  <tr><td>测试学院</td><td>测试科室</td><td>测试岗位</td><td>临时</td><td>20</td><td>20</td><td>20</td><td>5</td><td>8</td><td>40</td><td>5</td><td>5</td><td>5</td><td>详细</td><td>我要选择</td></tr>
</table>
</body></html>
''';
      final page = parseAolanFormPage(
        html,
        requestUrl: Uri.parse(
          '${base}mobile/rsbulid/r_3_3_st_gwyp.aspx?mobbz=1',
        ),
        fallbackTitle: '岗位应聘',
      );
      expect(page.available, isTrue);
      expect(page.tables, hasLength(1));
      expect(page.tables.first.headers, [
        '学院',
        '用工科室',
        '岗位名称',
        '岗位性质',
        '学生处工酬标准',
        '用工单位工酬标准',
        '工酬标准',
        '岗位数',
        '工时/岗',
        '总共时',
        '拟用工人数',
        '申报',
        '已批准',
      ]);
      expect(page.tables.first.rows, hasLength(1));
      expect(page.tables.first.rows.first, [
        '测试学院',
        '测试科室',
        '测试岗位',
        '临时',
        '20',
        '20',
        '20',
        '5',
        '8',
        '40',
        '5',
        '5',
        '5',
      ]);
    });

    test('基本信息页的「学院: 测试学院」头字段解析为只读字段', () {
      const html = '''
<html><body>
<table>
<tr id="xdm_xs2"><td class="TDP" id="xdm_xs">学院:<span id="y_xdm">测试学院</span></td></tr>
<tr id="xh_xs2"><td class="TDP" id="xh_xs">学号:<span id="y_xh">202512340001</span></td></tr>
<tr id="sfybddm_xs2"><td><table>
  <tr><td>项目：</td><td>是否已报到</td></tr>
  <tr><td>申报值：</td><td><input type="text" readonly value="是" /></td></tr>
</table></td></tr>
</table>
</body></html>
''';
      final page = parseAolanFormPage(
        html,
        requestUrl: Uri.parse(
          '${base}mobile/rsbulid/r_3_3_st_jbxg.aspx?mobbz=1',
        ),
        fallbackTitle: '我的基本信息',
      );
      expect(page.available, isTrue);
      expect(page.fields, hasLength(3));
      expect(page.fields[0].key, 'xdm');
      expect(page.fields[0].label, '学院');
      expect(page.fields[0].declaredValue, '测试学院');
      expect(page.fields[1].label, '学号');
      expect(page.fields[1].declaredValue, '202512340001');
      expect(page.fields[2].label, '是否已报到');
    });

    test('辅导员评测页解析测评要点、评分、建议与总分', () {
      const html = '''
<html><body>
<table>
<tr><td>辅导员:<select name="fdyxm" id="fdyxm"><option selected="selected" value="T001">测试辅导员</option></select></td></tr>
<tr id="cp1_xs2"><td style="text-align:center" class="TDP">1</td><td class="TDP">政治思想坚定（5分）</td><td><table><tr><td><input name="cp1" type="text" value="5.0" /></td></tr></table></td></tr>
<tr id="cp2_xs2"><td style="text-align:center" class="TDP">2</td><td class="TDP">工作责任心强（5分）</td><td><table><tr><td><input name="cp2" type="text" value="" /></td></tr></table></td></tr>
<tr id="yjjy_xs2"><td class="TDP">3</td><td class="TDP">对于辅导员的工作，你还有何意见和好的建议？</td><td><table><tr><td><textarea name="yjjy">测试建议</textarea></td></tr></table></td></tr>
<tr id="cpzf_xs2"><td class="TDP">4</td><td class="TDP">总分</td><td><table><tr><td><input name="cpzf" type="text" readonly value="5.0" /></td></tr></table></td></tr>
</table>
</body></html>
''';
      final page = parseAolanFormPage(
        html,
        requestUrl: Uri.parse(
          '${base}mobile/rsbulid/r_3_3_st_fdyue.aspx?mobbz=1',
        ),
        fallbackTitle: '辅导员评测',
      );
      expect(page.available, isTrue);
      expect(page.title, '辅导员评测');
      expect(page.fields, hasLength(5));
      expect(page.fields[0].label, '辅导员');
      expect(page.fields[0].declaredValue, '测试辅导员');
      expect(page.fields[1].key, 'cp1');
      expect(page.fields[1].label, '1 政治思想坚定（5分）');
      expect(page.fields[1].declaredValue, '5.0');
      expect(page.fields[2].declaredValue, isEmpty);
      expect(page.fields[3].label, contains('意见和好的建议'));
      expect(page.fields[3].declaredValue, '测试建议');
      expect(page.fields[4].label, '4 总分');
      expect(page.fields[4].declaredValue, '5.0');
    });

    test('班主任测评页从页面头部解析班主任姓名', () {
      const html = '''
<html><body>
<table><tr><td>班主任: 测试教师</td></tr></table>
<table>
<tr id="cp1_xs2"><td>1</td><td>政治素质高（4分）</td><td><input name="cp1" value="4.0" /></td></tr>
<tr id="cpzf_xs2"><td>2</td><td>总分</td><td><input name="cpzf" readonly value="4.0" /></td></tr>
</table>
</body></html>
''';
      final page = parseAolanFormPage(
        html,
        requestUrl: Uri.parse(
          '${base}mobile/rsbulid/r_3_3_st_bzrcp.aspx?mobbz=1',
        ),
        fallbackTitle: '班主任测评',
      );
      expect(page.fields.first.label, '班主任');
      expect(page.fields.first.declaredValue, '测试教师');
      expect(
        page.fields.where((f) => f.label == '2 总分').single.declaredValue,
        '4.0',
      );
    });

    test('含权限提示但仍有表单内容时保留只读字段并展示提示', () {
      const html = '''
<html><body>
<table>
<tr id="sqly_xs2"><td><table>
  <tr><td>项目：</td><td>申请理由</td></tr>
  <tr><td>申报值：</td><td><input type="text" readonly value="测试理由" /></td></tr>
</table></td></tr>
</table>
<div>权限没开放,不能使用</div>
</body></html>
''';
      final page = parseAolanFormPage(
        html,
        requestUrl: Uri.parse(
          '${base}mobile/rsbulid/r_3_3_st_fzxzz.aspx?mobbz=1',
        ),
        fallbackTitle: '发展型资助',
      );
      expect(page.available, isTrue);
      expect(page.notice, contains('权限没开放'));
      expect(page.fields, hasLength(1));
      expect(page.fields.first.label, '申请理由');
      expect(page.fields.first.declaredValue, '测试理由');
    });

    test('权限未开放页面返回不可用与提示', () {
      final page = parseAolanFormPage(
        '<html><body>权限没开放,不能使用</body></html>',
        requestUrl: Uri.parse(
          '${base}mobile/rsbulid/r_3_3_st_hjlx.aspx?mobbz=1',
        ),
        fallbackTitle: '寒假留校申请',
      );
      expect(page.available, isFalse);
      expect(page.title, '寒假留校申请');
      expect(page.notice, contains('权限没开放'));
      expect(page.fields, isEmpty);
    });
  });

  group('奥蓝日志脱敏', () {
    test('密码哈希、验证码与账号按敏感字段脱敏', () {
      expect(
        DiagnosticRedactor.replacementForKey('pas1s'),
        DiagnosticRedactor.secret,
      );
      expect(
        DiagnosticRedactor.replacementForKey('pas2s'),
        DiagnosticRedactor.secret,
      );
      expect(
        DiagnosticRedactor.replacementForKey('vcode'),
        DiagnosticRedactor.secret,
      );
      expect(
        DiagnosticRedactor.replacementForKey('userbh'),
        DiagnosticRedactor.personal,
      );
      expect(
        DiagnosticRedactor.replacementForKey('xm'),
        DiagnosticRedactor.personal,
      );
      expect(
        DiagnosticRedactor.replacementForKey('xh'),
        DiagnosticRedactor.personal,
      );
      expect(DiagnosticRedactor.replacementForKey('y_cxy'), isNull);
    });
  });

  test('事务目录覆盖各只读板块且不包含问卷、投票与在线考试', () {
    final kms = aolanForms.map((f) => f.km).toList();
    final labels = aolanForms.map((f) => f.label).toList();
    expect(
      kms,
      containsAll([
        'st_jbxg',
        'st_jjrqx',
        'st_gwyp',
        'st_hp_zh',
        'st_xscgdj',
        'st_xsgb',
        'st_fdyue',
        'st_bzrcp',
      ]),
    );
    expect(labels, containsAll(['我的基本信息', '节假日去向', '岗位应聘', '辅导员评测', '班主任测评']));
    expect(
      aolanForms.map((f) => f.section).toSet(),
      containsAll(['个人信息', '事务大厅', '资助', '勤工助学', '学业学风', '成长记录', '辅导员评测']),
    );
    expect(
      kms,
      isNot(
        anyOf(
          contains('st_tp_fdy'),
          contains('tm_wj_jy'),
          contains('tm_ks_jy'),
        ),
      ),
    );
  });

  group('奥蓝评分表模型', () {
    test('按各项满分比例分配总分且校验总分边界', () {
      const form = AolanEvaluationForm(
        signature: 'sig',
        kind: AolanEvaluationKind.counselor,
        term: '2026-2027-1',
        target: '示例对象',
        canSubmit: true,
        criteria: [
          AolanEvaluationCriterion(title: '项目一', max: 2),
          AolanEvaluationCriterion(title: '项目二', max: 3),
        ],
      );
      expect(form.maximum, 5);
      expect(form.distribute(0), [0, 0]);
      expect(form.distribute(3), [1, 2]);
      expect(form.distribute(5), [2, 3]);
      expect(() => form.distribute(6), throwsRangeError);
    });

    test('校验评分表与互评进度 JSON 字段', () {
      final form = AolanEvaluationForm.fromJson({
        'signature': 'sig',
        'kind': 'adviser',
        'term': '2026-2027-1',
        'target': '示例对象',
        'canSubmit': true,
        'criteria': [
          {'title': '项目一', 'max': 10, 'current': 8},
          {'title': '项目二', 'max': 5, 'current': null},
        ],
      });
      expect(form.kind, AolanEvaluationKind.adviser);
      expect(form.currentTotal, isNull);
      expect(
        () => AolanEvaluationForm.fromJson({
          'signature': 'sig',
          'kind': 'adviser',
          'criteria': [
            {'title': '项目一', 'max': 10, 'current': 11},
          ],
        }),
        throwsFormatException,
      );
      final peer = AolanPeerProgress.fromJson({
        'term': '2026-2027-1',
        'count': 2,
        'total': 20,
        'signature': 'peer:hash',
        'filled': true,
        'ready': true,
      });
      expect(peer.count, 2);
      expect(
        () => AolanPeerProgress.fromJson({'term': 'x', 'count': 0}),
        throwsFormatException,
      );
    });
  });
}
