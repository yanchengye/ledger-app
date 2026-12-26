// Static site edge function: returns the 爱记账 intro + download page as HTML.
Deno.serve((_req) => {
  const ICON = "https://fcillijucgumbwshikzt.supabase.co/storage/v1/object/public/site/icon.png";
  const BASE = "https://fcillijucgumbwshikzt.supabase.co/storage/v1/object/public/site";
  const html = `<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width, initial-scale=1" />
<title>爱记账 · 3 秒记一笔</title>
<style>
  :root { --ink:#1D1D1F; --ink2:#6F6F6C; --primary:#0E8F8D; }
  * { box-sizing: border-box; margin:0; padding:0; }
  body { font-family: -apple-system,BlinkMacSystemFont,"PingFang SC","Microsoft YaHei",sans-serif; color:var(--ink); background:linear-gradient(180deg,#FBF3EA,#F3E6DB); min-height:100vh; line-height:1.6; }
  .wrap { max-width:720px; margin:0 auto; padding:40px 20px 60px; }
  .hero { text-align:center; padding:30px 0 20px; }
  .logo { width:112px; height:112px; border-radius:28px; box-shadow:0 12px 30px rgba(36,18,16,.18); }
  h1 { font-size:30px; letter-spacing:3px; margin:18px 0 4px; }
  .tag { color:#8A7A6B; font-size:15px; }
  .card { background:rgba(255,255,255,.7); border:1px solid rgba(255,255,255,.9); border-radius:20px; padding:22px; margin-top:22px; box-shadow:0 8px 24px rgba(36,18,16,.06); }
  .card h2 { font-size:18px; margin-bottom:12px; }
  .feats { list-style:none; }
  .feats li { padding:7px 0 7px 26px; position:relative; color:#4a463f; font-size:14.5px; }
  .feats li::before { content:""; position:absolute; left:0; top:13px; width:8px; height:8px; border-radius:50%; background:var(--primary); }
  .dl-btn { display:block; text-align:center; background:var(--primary); color:#fff; text-decoration:none; font-size:17px; font-weight:700; padding:15px 20px; border-radius:14px; margin-top:16px; box-shadow:0 8px 20px rgba(14,143,141,.3); }
  .dl-btn:active { transform:scale(.98); }
  .hint { color:#8A7A6B; font-size:12.5px; text-align:center; margin-top:12px; }
  .meta { color:#999792; font-size:12.5px; text-align:center; margin-top:30px; }
</style>
</head>
<body>
<div class="wrap">
  <div class="hero">
    <img class="logo" src="${ICON}" alt="爱记账"/>
    <h1>爱记账</h1>
    <div class="tag">3 秒记一笔 · 把日子记清楚</div>
  </div>

  <div class="card">
    <h2>这是什么</h2>
    <p style="color:#4a463f;font-size:14.5px;">「爱记账」是一款个人 + 家庭共享记账 App。随手记一笔，家人共用一本账，谁付了多少一目了然。数据在本机，登录后家庭账本自动同步。</p>
  </div>

  <div class="card">
    <h2>能做什么</h2>
    <ul class="feats">
      <li>3 秒记一笔，金额精确到分</li>
      <li>个人 + 家庭共享账本，凭邀请码拉家人一起记</li>
      <li>月度/年度预算，超支提醒</li>
      <li>收支统计、分类排行、成员分摊</li>
      <li>收支日历、账单明细、CSV 导出</li>
      <li>数据存本机，可选云同步</li>
    </ul>
  </div>

  <div class="card" id="download">
    <h2>下载安装</h2>
    <p style="color:#4a463f;font-size:14px;">点下面的按钮下载 <b>v0.1.0</b>，会自动识别你的手机架构。</p>
    <a class="dl-btn" id="autoBtn" href="#">下载 爱记账</a>
    <div class="hint">安卓手机下载后，需在系统提示里允许「安装未知来源应用」。</div>
    <p style="margin-top:14px;font-size:13px;color:#6F6F6C;">手动选择版本：
      <a href="${BASE}/download/app-arm64-v8a-release.apk" style="color:var(--primary)">arm64</a> ·
      <a href="${BASE}/download/app-armeabi-v7a-release.apk" style="color:var(--primary)">armv7</a> ·
      <a href="${BASE}/download/app-x86_64-release.apk" style="color:var(--primary)">x86_64</a>
    </p>
  </div>

  <div class="meta">爱记账 · v0.1.0 · 安卓</div>
</div>

<script>
  var BASE = "${BASE}";
  function pick() {
    var ua = navigator.userAgent || "";
    if (/x86_64/i.test(ua)) return "app-x86_64-release.apk";
    if (/armeabi|armv7|armv6/i.test(ua)) return "app-armeabi-v7a-release.apk";
    return "app-arm64-v8a-release.apk";
  }
  document.getElementById("autoBtn").href = BASE + "/download/" + pick();
</script>
</body>
</html>`;

  return new Response(html, {
    headers: {
      "Content-Type": "text/html; charset=utf-8",
      "Cache-Control": "no-cache",
    },
  });
});