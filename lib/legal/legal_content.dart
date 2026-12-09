/// 与 Web `share-web/lib/legal-content.js` 对齐的站内文案。
class LegalContent {
  LegalContent._();

  static const icpLicense = '赣ICP备2026014289号-2';
  static const supportEmail = '290448666@qq.com';
  static const siteBase = 'https://tihu.life';
  static const termsUrl = '$siteBase/legal/terms';
  static const privacyUrl = '$siteBase/legal/privacy';

  static const termsTitle = '用户协议';
  static const privacyTitle = '隐私政策';

  static const termsSections = <LegalSection>[
    LegalSection(
      '一、服务说明',
      '醍醐（含 Web 与 App，下称「本服务」）由运营方提供，用于个人记录念头、践行安排，以及浏览、发布感悟等内容。使用本服务即表示你已阅读并同意本协议。',
    ),
    LegalSection(
      '二、账号与安全',
      '你应妥善保管账号与验证信息，对账号下的操作负责。发现异常请及时通过「联系反馈」或邮箱联系我们。我们有权对违法违规、侵权或滥用行为采取限制、删除内容或终止服务等措施。',
    ),
    LegalSection(
      '三、用户内容',
      '你在本服务发布、上传的文字、图片等内容，应保证拥有合法权利，且不违反法律法规及公序良俗。你授权我们为提供、展示、存储、备份本服务之目的，在必要范围内使用该等内容。涉及他人合法权益的，责任由你自行承担。',
    ),
    LegalSection(
      '四、AI 辅助功能',
      '本服务可能提供基于第三方大模型接口的写作、润色、识图等辅助能力。AI 输出仅供参考，可能存在不准确或不当内容，不构成专业建议。你应自行审核后再发布或使用；对外发布时请按要求标明 AI 生成或辅助生成（如适用）。',
    ),
    LegalSection(
      '五、禁止行为',
      '禁止利用本服务从事违法犯罪、侵害他人权益、传播违法不良信息、破坏系统安全、恶意刷量或未经授权的爬取与攻击等行为。',
    ),
    LegalSection(
      '六、服务变更与中止',
      '我们可能根据运营需要调整、中止或终止部分或全部服务，并尽量提前告知。因不可抗力、网络或第三方服务故障造成的中断，将在合理范围内协助处理。',
    ),
    LegalSection(
      '七、免责与争议',
      '在法律允许范围内，我们对间接损失不作赔偿。本协议适用中华人民共和国法律。争议协商不成的，提交运营方所在地有管辖权的人民法院解决。',
    ),
    LegalSection(
      '八、联系我们',
      '意见、投诉与举报请通过站内「联系反馈 / 投诉举报」提交，或发送邮件至 $supportEmail。本协议更新日期：2026-12-08。',
    ),
  ];

  static const privacySections = <LegalSection>[
    LegalSection(
      '一、我们收集的信息',
      '为提供服务，可能收集：账号信息（如邮箱）、你主动填写或上传的内容、设备与日志信息（如设备型号、系统版本、崩溃日志）、为实现提醒/定位城市等功能而在你授权后获取的相关权限数据。',
    ),
    LegalSection(
      '二、信息的使用',
      '用于账号认证、内容同步与展示、安全风控、客户支持、产品改进，以及在你授权范围内的提醒、定位城市等功能。不会向无关第三方出售你的个人信息。',
    ),
    LegalSection(
      '三、存储与委托处理',
      '数据可能存储于云服务商（如数据库、对象存储）。我们仅在实现服务所必需的范围内委托处理，并要求其采取合理保护措施。',
    ),
    LegalSection(
      '四、权限说明',
      '相机/相册用于上传图片与封面；麦克风用于语音输入；通知用于日程提醒；定位用于城市展示（可拒绝）。你可以在系统设置中随时关闭权限，但可能导致对应功能不可用。',
    ),
    LegalSection(
      '五、你的权利',
      '你可查阅、更正账号相关信息，可通过「联系反馈」申请注销账号。注销后我们将按法规删除或匿名化你的个人信息，法律法规另有规定的除外。',
    ),
    LegalSection(
      '六、未成年人',
      '若你为未成年人，请在监护人指导下使用本服务并阅读本政策。',
    ),
    LegalSection(
      '七、联系我们',
      '隐私相关问题请发送邮件至 $supportEmail，或通过应用内「投诉举报 / 联系反馈」联系。本政策更新日期：2026-12-08。',
    ),
  ];
}

class LegalSection {
  const LegalSection(this.heading, this.body);
  final String heading;
  final String body;
}
