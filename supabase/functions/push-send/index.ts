// 爱记账 · 华为推送服务端（Supabase Edge Function: push-send）
//
// 由 App 在成功上传新的家庭账单改动后调用（携带用户登录态 JWT）。
// 流程：验证用户 → 只保留“调用者自己所在家庭”的账本 → 查这些家庭的其他成员
//       → 查他们的华为推送 Token（device_tokens）→ 用服务端配置的华为 OAuth
//       客户端换 access token → 调 Push Kit REST API (v3) 发通知。
//
// 在 Supabase 项目里需要配置的 Edge Function Secrets：
//   PUSH_CLIENT_ID     华为 AppGallery Connect → 项目设置 → 常规 → OAuth 2.0 客户端 ID
//   PUSH_CLIENT_SECRET 同一位置的 Client Secret（只存在服务端，绝不写进 App）
//   PUSH_PROJECT_ID    项目 ID（AGC 项目设置 → 常规 → 项目 ID；数字，如 101653523866291949）
// 可选：
//   PUSH_API_BASE      默认 https://push-api.cloud.huawei.com
//   PUSH_OAUTH_URL     默认 https://oauth-login.cloud.huawei.com/oauth2/v3/token
//
// 部署方式见 docs/HUAWEI_PUSH.md（Supabase CLI 或 Dashboard 粘贴代码）。

// deno-lint-ignore-file no-explicit-any

const OAUTH_URL =
  Deno.env.get('PUSH_OAUTH_URL') ??
  'https://oauth-login.cloud.huawei.com/oauth2/v3/token';
const API_BASE =
  Deno.env.get('PUSH_API_BASE') ?? 'https://push-api.cloud.huawei.com';
const FUNCTION_VERSION = 1;

const CATEGORY_LABELS: Record<string, string> = {
  food: '餐饮',
  shopping: '购物',
  daily: '日用',
  housing: '住房',
  transport: '交通',
  medical: '医疗',
  education: '教育',
  entertain: '娱乐',
  pet: '宠物',
  social: '人情',
  other: '其他',
  salary: '工资',
  bonus: '奖金',
  refund: '退款',
  other_income: '其他收入',
};

const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers':
    'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

function json(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json; charset=utf-8', ...CORS },
  });
}

function yuan(cents: number): string {
  return (cents / 100).toFixed(2);
}

/** One compact Chinese notification line for a new / edited / deleted entry. */
function describe(e: any, payerName: string): string {
  const label = CATEGORY_LABELS[String(e.category)] ?? '其他';
  const kind = e.type === 'income' ? '收入' : '支出';
  const action = e.deleted ? '删除了一笔' : e.created ? '记了一笔' : '修改了一笔';
  const amount = `¥${yuan(Number(e.amount_cents) || 0)}`;
  if (e.deleted) return `${payerName} ${action}：${label} ${amount}`;
  return `${payerName} ${action}：${label} ${kind} ${amount}`;
}

/** OAuth2 client_credentials → access token (cached until just before expiry). */
let cachedToken: { value: string; expiresAt: number } | null = null;
async function accessToken(): Promise<string> {
  const now = Date.now();
  if (cachedToken && cachedToken.expiresAt > now + 60_000) {
    return cachedToken.value;
  }
  const id = Deno.env.get('PUSH_CLIENT_ID');
  const secret = Deno.env.get('PUSH_CLIENT_SECRET');
  if (!id || !secret) {
    throw new Error('缺少 PUSH_CLIENT_ID / PUSH_CLIENT_SECRET 服务端配置');
  }
  const res = await fetch(OAUTH_URL, {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'client_credentials',
      client_id: id,
      client_secret: secret,
    }),
  });
  const data = await res.json();
  if (!res.ok || !data.access_token) {
    throw new Error(
      `华为 OAuth 取 token 失败：${res.status} ${JSON.stringify(data).slice(0, 300)}`,
    );
  }
  cachedToken = {
    value: data.access_token,
    expiresAt: now + (Number(data.expires_in) || 3600) * 1000,
  };
  return cachedToken.value;
}

/** Sends one notification message to one device token via Push Kit API v3. */
async function sendOne(
  token: string,
  access: string,
  projectId: string,
  title: string,
  body: string,
): Promise<{ ok: boolean; code?: string }> {
  const url = `${API_BASE}/v3/${projectId}/messages:send`;
  const message = {
    validate_only: false,
    message: {
      token: [token],
      notification: { title, body },
      android: {
        notification: {
          title,
          body,
          click_action: { type: 1 }, // open the app's launcher activity
          notify_id: 7101 + FUNCTION_VERSION,
          auto_clear: 86400000, // ms, 24h
          importance: 'NORMAL',
          style: 0,
        },
        ttl: '86400s',
        collapse_key: -1,
      },
    },
  };
  const res = await fetch(url, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${access}`,
      'Content-Type': 'application/json; charset=utf-8',
    },
    body: JSON.stringify(message),
  });
  let data: any = null;
  try {
    data = await res.json();
  } catch (_) {
    // ignore non-json responses
  }
  const code = String(data?.code ?? res.status);
  const ok = res.ok && code === '80000000';
  if (!ok) {
    console.warn(
      `Push send failed for ${token.slice(0, 8)}…: ${res.status} ${JSON.stringify(data ?? {}).slice(0, 300)}`,
    );
  }
  return { ok, code };
}

Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS });
  if (req.method !== 'POST') return json(405, { error: 'method not allowed' });

  // ---- 1. identify the caller ----
  const authHeader = req.headers.get('Authorization') ?? '';
  if (!authHeader.startsWith('Bearer ')) {
    return json(401, { error: 'missing user token' });
  }
  const userToken = authHeader.slice('Bearer '.length);
  const supabaseUrl = Deno.env.get('SUPABASE_URL')!;
  const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
  const userRes = await fetch(`${supabaseUrl}/auth/v1/user`, {
    headers: { Authorization: `Bearer ${userToken}`, apikey: serviceKey },
  });
  if (!userRes.ok) return json(401, { error: 'invalid user token' });
  const user = await userRes.json();
  const senderId: string = user.id;

  // ---- 2. parse the changed entries sent by the app ----
  let payload: any;
  try {
    payload = await req.json();
  } catch (_) {
    return json(400, { error: 'invalid json' });
  }
  const entries: any[] = Array.isArray(payload?.entries) ? payload.entries : [];
  if (entries.length === 0) return json(200, { sent: 0, reason: 'no entries' });

  const ledgerIds = [
    ...new Set(entries.map((e) => String(e.ledger_id))),
  ].filter((id) => /^[0-9a-f-]{36}$/i.test(id));
  if (ledgerIds.length === 0) return json(200, { sent: 0, reason: 'no ledgers' });

  const serviceHeaders = {
    apikey: serviceKey,
    Authorization: `Bearer ${serviceKey}`,
  };
  const ledgerRes = await fetch(
    `${supabaseUrl}/rest/v1/ledgers?id=in.(${ledgerIds.join(',')})&select=id,kind,family_id,deleted_at`,
    { headers: serviceHeaders },
  );
  const ledgers: any[] = await ledgerRes.json();
  const candidateFamilyIds = [
    ...new Set(
      ledgers
        .filter((l) => l.kind === 'family' && l.family_id)
        .map((l) => String(l.family_id)),
    ),
  ];
  if (candidateFamilyIds.length === 0) {
    return json(200, { sent: 0, reason: 'not family' });
  }

  // ---- 3. recipients: members of those families except the sender ----
  // Also verifies the sender really belongs to the family (security: a client
  // must not be able to push to a family it is not a member of).
  const membersRes = await fetch(
    `${supabaseUrl}/rest/v1/family_members?family_id=in.(${candidateFamilyIds.join(',')})&select=user_id,family_id,display_name`,
    { headers: serviceHeaders },
  );
  const allMembers: any[] = await membersRes.json();
  const senderFamilies = new Set(
    allMembers
      .filter((m) => String(m.user_id) === senderId)
      .map((m) => String(m.family_id)),
  );
  if (senderFamilies.size === 0) {
    return json(200, { sent: 0, reason: 'sender not in family' });
  }
  const recipientIds = [
    ...new Set(
      allMembers
        .filter((m) => senderFamilies.has(String(m.family_id)))
        .map((m) => String(m.user_id))
        .filter((id) => id !== senderId),
    ),
  ];
  if (recipientIds.length === 0) {
    return json(200, { sent: 0, reason: 'no other members' });
  }

  const tokensRes = await fetch(
    `${supabaseUrl}/rest/v1/device_tokens?user_id=in.(${recipientIds.join(',')})&platform=eq.huawei&select=token,user_id`,
    { headers: serviceHeaders },
  );
  const tokenRows: any[] = await tokensRes.json();
  if (tokenRows.length === 0) return json(200, { sent: 0, reason: 'no devices' });

  // ---- 4. build one summary message from the DATABASE rows ----
  // Never trust text from the client request: title/body are built only from
  // typed/numeric columns of the entries that really live in the sender's
  // family ledgers. Only the entry ids are taken from the request.
  const entryIds = entries
    .map((e) => String(e.id))
    .filter((id) => /^[0-9a-f-]{36}$/i.test(id));
  if (entryIds.length === 0) return json(200, { sent: 0, reason: 'no entry ids' });
  const entryRes = await fetch(
    `${supabaseUrl}/rest/v1/entries?id=in.(${entryIds.join(',')})&select=id,ledger_id,created_by,payer_name,type,amount_cents,category,created_at,updated_at,deleted_at`,
    { headers: serviceHeaders },
  );
  const dbEntries: any[] = await entryRes.json();
  const allowedLedgerIds = new Set(
    ledgers
      .filter((l) => senderFamilies.has(String(l.family_id)))
      .map((l) => String(l.id)),
  );
  const visible = dbEntries.filter((e) =>
    allowedLedgerIds.has(String(e.ledger_id)),
  );
  if (visible.length === 0) return json(200, { sent: 0, reason: 'no visible entries' });
  const lines = visible.slice(0, 3).map((row) =>
    describe(
      {
        type: row.type,
        amount_cents: row.amount_cents,
        category: row.category,
        deleted: row.deleted_at != null,
        created: row.created_at === row.updated_at,
      },
      (row.payer_name || '').trim() || senderName,
    ),
  );
  if (visible.length > 3) lines.push(`…还有 ${visible.length - 3} 项更新`);
  const title = '家庭账本更新';
  const body = lines.join('\n');
  // ---- 5. send ----
  let access: string;
  try {
    access = await accessToken();
  } catch (e) {
    console.error(String(e));
    return json(500, { error: String(e) });
  }
  const projectId = Deno.env.get('PUSH_PROJECT_ID');
  if (!projectId) {
    return json(500, { error: '缺少 PUSH_PROJECT_ID 服务端配置' });
  }
  let sent = 0;
  const failed: string[] = [];
  for (const row of tokenRows) {
    const result = await sendOne(
      String(row.token),
      access,
      projectId,
      title,
      body,
    );
    if (result.ok) sent++;
    else failed.push(String(row.token));
    // Best effort cleanup: tokens rejected by Huawei as invalid/unknown.
    if (
      !result.ok &&
      ['80300007', '81000001', '80200001'].includes(result.code ?? '')
    ) {
      await fetch(
        `${supabaseUrl}/rest/v1/device_tokens?token=eq.${encodeURIComponent(String(row.token))}`,
        { method: 'DELETE', headers: serviceHeaders },
      );
    }
  }
  return json(200, { sent, failed: failed.length, devices: tokenRows.length });
});