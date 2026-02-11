const express = require('express');
const axios = require('axios');
const { createClient } = require('@supabase/supabase-js');

const app = express();

// Capture raw body for HMAC signature forwarding to n8n
app.use(express.json({
  verify: (req, res, buf) => {
    req.rawBody = buf;
  }
}));

// Log all incoming requests for debugging
app.use((req, res, next) => {
  log('DEBUG', `${req.method} ${req.originalUrl}`);
  next();
});

// --- Config ---
const PORT = process.env.PORT || 3000;
const N8N_WEBHOOK_URL = process.env.N8N_WEBHOOK_URL || 'http://n8n:5678';
const N8N_WEBHOOK_PATH = process.env.N8N_WEBHOOK_PATH || '/webhook/b10c0895-c7e3-4341-b40f-ba2e4756f6bb';
const META_ACCESS_TOKEN = process.env.META_ACCESS_TOKEN;
const META_PHONE_NUMBER_ID = process.env.META_PHONE_NUMBER_ID;
const META_VERIFY_TOKEN = process.env.META_VERIFY_TOKEN || 'n8n_orchestrator_webhook';
const AGENT_TIMEOUT_MS = (parseInt(process.env.AGENT_TIMEOUT_MINUTES) || 30) * 60 * 1000;
const HANDBACK_TRIGGER = (process.env.HANDBACK_TRIGGER || '#handback').toLowerCase();
const AGENT_PICKUP_TIMEOUT_MS = (parseInt(process.env.AGENT_PICKUP_TIMEOUT_SECONDS) || 30) * 1000;

// --- SalesIQ iahub Config (.com region) ---
const SALESIQ_SCREEN_NAME = process.env.SALESIQ_SCREEN_NAME || 'iahub';
const SALESIQ_APP_ID = process.env.SALESIQ_APP_ID || '1068208000000002238';
const SALESIQ_DEPT_ID = process.env.SALESIQ_DEPT_ID || '1068208000000002022';
const SALESIQ_CLIENT_ID = process.env.SALESIQ_CLIENT_ID;
const SALESIQ_CLIENT_SECRET = process.env.SALESIQ_CLIENT_SECRET;
const SALESIQ_REFRESH_TOKEN = process.env.SALESIQ_REFRESH_TOKEN;

const SALESIQ_ACCOUNTS_URL = process.env.SALESIQ_ACCOUNTS_URL || 'https://accounts.zoho.com';
const SALESIQ_BASE = process.env.SALESIQ_BASE_URL || 'https://salesiq.zoho.com';
const META_API_BASE = 'https://graph.facebook.com/v21.0';

// --- SalesIQ Token Management ---
let salesiqAccessToken = process.env.SALESIQ_ACCESS_TOKEN;
let tokenExpiresAt = 0; // force refresh on first use

async function refreshSalesIQToken() {
  if (Date.now() < tokenExpiresAt) return;
  if (!SALESIQ_REFRESH_TOKEN || !SALESIQ_CLIENT_ID) {
    log('WARN', 'No SalesIQ refresh token configured');
    return;
  }
  try {
    const res = await axios.post(`${SALESIQ_ACCOUNTS_URL}/oauth/v2/token`, null, {
      params: {
        grant_type: 'refresh_token',
        client_id: SALESIQ_CLIENT_ID,
        client_secret: SALESIQ_CLIENT_SECRET,
        refresh_token: SALESIQ_REFRESH_TOKEN
      }
    });
    salesiqAccessToken = res.data.access_token;
    tokenExpiresAt = Date.now() + 55 * 60 * 1000;
    log('INFO', 'SalesIQ token refreshed');
  } catch (err) {
    log('ERROR', 'Failed to refresh SalesIQ token', err.response?.data || err.message);
  }
}

// --- Supabase ---
const supabase = createClient(process.env.SUPABASE_URL, process.env.SUPABASE_KEY);

// --- In-memory tracking for operator message polling ---
// wa_id -> last seen operator message sequence_id
const lastSeenMsgSeq = new Map();
// wa_id -> boolean (whether an agent has responded after handoff)
const agentPickedUp = new Map();
// wa_id -> {siqId, numId} (previous SalesIQ conversation for reconnection)
const prevSalesiqConv = new Map();

// --- Helpers ---
function log(level, msg, data) {
  const ts = new Date().toISOString();
  console.log(`[${ts}] [${level}] ${msg}`, data ? JSON.stringify(data) : '');
}

async function getRouting(waId) {
  const { data, error } = await supabase
    .from('conversation_routing')
    .select('*')
    .eq('wa_id', waId)
    .single();
  if (error && error.code !== 'PGRST116') {
    log('ERROR', 'Supabase lookup failed', error);
  }
  return data;
}

async function setRouting(waId, fields) {
  const { data: existing } = await supabase
    .from('conversation_routing')
    .select('id')
    .eq('wa_id', waId)
    .single();

  if (existing) {
    await supabase
      .from('conversation_routing')
      .update({ ...fields, last_activity: new Date().toISOString() })
      .eq('wa_id', waId);
  } else {
    await supabase
      .from('conversation_routing')
      .insert({ wa_id: waId, ...fields });
  }
}

async function sendWhatsAppMessage(to, text) {
  try {
    await axios.post(
      `${META_API_BASE}/${META_PHONE_NUMBER_ID}/messages`,
      {
        messaging_product: 'whatsapp',
        to,
        type: 'text',
        text: { body: text }
      },
      { headers: { Authorization: `Bearer ${META_ACCESS_TOKEN}`, 'Content-Type': 'application/json' } }
    );
    log('INFO', `Sent WhatsApp message to ${to}`);
  } catch (err) {
    log('ERROR', 'Failed to send WhatsApp message', err.response?.data || err.message);
  }
}

async function forwardToN8n(req) {
  // n8n WhatsApp Trigger registers webhook at /webhook/<id>/webhook (double webhook path)
  // Must forward raw body + X-Hub-Signature-256 header for n8n's HMAC verification
  const n8nPath = `${N8N_WEBHOOK_PATH}/webhook`;
  const headers = { 'Content-Type': 'application/json' };

  // Forward the HMAC signature from Meta so n8n can verify
  const signature = req.headers['x-hub-signature-256'];
  if (signature) {
    headers['x-hub-signature-256'] = signature;
  }

  try {
    await axios.post(`${N8N_WEBHOOK_URL}${n8nPath}`, req.rawBody || JSON.stringify(req.body), {
      headers,
      timeout: 30000,
      // Send as buffer/string, not parsed object, to preserve exact bytes for HMAC
      transformRequest: [(data) => data]
    });
    log('INFO', 'Forwarded to n8n');
  } catch (err) {
    log('ERROR', 'Failed to forward to n8n', err.response?.data || err.message);
  }
}

function extractMessageText(messages) {
  if (!messages || !messages.length) return null;
  const msg = messages[0];
  if (msg.type === 'text') return msg.text?.body;
  if (msg.type === 'image') return '[Image received]';
  if (msg.type === 'document') return '[Document received]';
  if (msg.type === 'audio') return '[Voice note received]';
  if (msg.type === 'interactive') {
    return msg.interactive?.button_reply?.title || msg.interactive?.list_reply?.title || '[Interactive reply]';
  }
  return `[${msg.type} message]`;
}

// =======================================================
// Chat History Functions
// =======================================================

async function getChatHistory(waId, limit = 10) {
  try {
    const { data, error } = await supabase
      .from('n8n_chat_histories')
      .select('id, session_id, message')
      .eq('session_id', waId)
      .order('id', { ascending: false })
      .limit(limit);

    if (error) {
      log('ERROR', 'Failed to fetch chat history', error);
      return [];
    }
    // Reverse to chronological order (newest-first → oldest-first)
    return (data || []).reverse();
  } catch (err) {
    log('ERROR', 'Error fetching chat history', err.message);
    return [];
  }
}

function formatHandoffSummary(history, customerName, contextSummary) {
  let summary = `Customer: ${customerName || 'Unknown'}\n`;
  summary += `Summary: ${contextSummary || 'Customer requested to speak with a human agent.'}\n`;

  if (!history || history.length === 0) return summary;

  // Extract just the customer messages (skip greetings and AI responses)
  const customerMessages = [];
  for (const row of history) {
    let msg = row.message;
    if (typeof msg === 'string') {
      try { msg = JSON.parse(msg); } catch (e) { continue; }
    }
    if (msg.type !== 'human') continue;

    let content = msg.content || '';
    // Human messages have nested JSON: {"type":"text","message":"actual text"}
    if (content.startsWith('{')) {
      try {
        const parsed = JSON.parse(content);
        content = parsed.message || parsed.text || content;
      } catch (e) { /* use raw content */ }
    }
    // Skip very short greetings
    if (content.length <= 5) continue;
    customerMessages.push(content);
  }

  // Extract key AI bot findings (look for substantive responses, not menus)
  const botFindings = [];
  for (const row of history) {
    let msg = row.message;
    if (typeof msg === 'string') {
      try { msg = JSON.parse(msg); } catch (e) { continue; }
    }
    if (msg.type !== 'ai') continue;
    const content = msg.content || '';
    // Skip HANDOFF_REQUEST, menus (contain "Please select"), and short greetings
    if (content.startsWith('HANDOFF_REQUEST:')) continue;
    if (content.includes('Please select an option')) continue;
    if (content.length < 50) continue;
    // This is likely a substantive response (e.g. case details)
    const truncated = content.length > 300 ? content.substring(0, 300) + '...' : content;
    botFindings.push(truncated);
  }

  if (customerMessages.length > 0) {
    summary += `\nCustomer said:\n`;
    // Show last 3 meaningful customer messages
    const recent = customerMessages.slice(-3);
    for (const msg of recent) {
      summary += `- "${msg}"\n`;
    }
  }

  if (botFindings.length > 0) {
    summary += `\nKey info from bot:\n`;
    // Show last 2 substantive bot findings
    const recent = botFindings.slice(-2);
    for (const finding of recent) {
      summary += `${finding}\n`;
    }
  }

  return summary;
}

// =======================================================
// SalesIQ Bridge Functions
// =======================================================

async function salesiqHeaders() {
  await refreshSalesIQToken();
  return {
    'Authorization': `Zoho-oauthtoken ${salesiqAccessToken}`,
    'Content-Type': 'application/json'
  };
}

async function checkAgentAvailability() {
  try {
    const headers = await salesiqHeaders();
    const res = await axios.get(
      `${SALESIQ_BASE}/api/v2/${SALESIQ_SCREEN_NAME}/operators`,
      { headers }
    );
    const operators = res.data?.data || [];
    const available = operators.filter(op => String(op.status_code) === '1');
    return { available: available.length > 0, agents: available };
  } catch (err) {
    log('ERROR', 'SalesIQ availability check failed', err.response?.data || err.message);
    return { available: false, agents: [] };
  }
}

async function createSalesIQConversation(waId, customerName, contextSummary) {
  try {
    const headers = await salesiqHeaders();
    const res = await axios.post(
      `${SALESIQ_BASE}/visitor/v2/${SALESIQ_SCREEN_NAME}/conversations`,
      {
        app_id: SALESIQ_APP_ID,
        department_id: SALESIQ_DEPT_ID,
        question: contextSummary || `WhatsApp customer ${customerName || waId} requesting live agent`,
        visitor: {
          user_id: `wa-${waId}`,
          name: customerName || `WhatsApp +${waId}`,
          email: `wa-${waId}@whatsapp.bridge`
        }
      },
      { headers }
    );

    const conv = res.data?.data;
    if (!conv?.id) {
      log('ERROR', 'SalesIQ conversation creation returned no ID', res.data);
      return null;
    }

    const siqId = conv.id;
    log('INFO', `Created SalesIQ conversation: ${siqId}`);

    // Get the numeric ID from the conversations list
    let numId = null;
    try {
      await new Promise(resolve => setTimeout(resolve, 1000)); // brief delay for SalesIQ to index
      const listRes = await axios.get(
        `${SALESIQ_BASE}/api/v2/${SALESIQ_SCREEN_NAME}/conversations?limit=5`,
        { headers }
      );
      const conversations = listRes.data?.data || [];
      // Find the conversation matching our visitor
      const match = conversations.find(c =>
        c.visitor?.user_id === `b-Rest_wa${waId}` ||
        c.question === (contextSummary || `WhatsApp customer ${customerName || waId} requesting live agent`)
      );
      if (match) {
        numId = match.id;
        log('INFO', `SalesIQ numeric ID: ${numId}`);
      }
    } catch (err) {
      log('WARN', 'Could not fetch numeric conversation ID', err.message);
    }

    return { siqId, numId };
  } catch (err) {
    log('ERROR', 'Failed to create SalesIQ conversation', err.response?.data || err.message);
    return null;
  }
}

async function sendToSalesIQ(siqId, text) {
  try {
    const headers = await salesiqHeaders();
    await axios.post(
      `${SALESIQ_BASE}/visitor/v2/${SALESIQ_SCREEN_NAME}/conversations/${siqId}/messages`,
      { text },
      { headers }
    );
    log('INFO', `Sent message to SalesIQ conversation ${siqId.substring(0, 20)}...`);
    return { sent: true };
  } catch (err) {
    const errorCode = err.response?.data?.error?.code;
    log('ERROR', 'Failed to send to SalesIQ', err.response?.data || err.message);
    // Error 6001 = "Conversation has been already ended"
    if (errorCode === 6001) {
      return { sent: false, conversationEnded: true };
    }
    return { sent: false, conversationEnded: false };
  }
}

async function getOperatorMessages(numId) {
  try {
    const headers = await salesiqHeaders();
    const res = await axios.get(
      `${SALESIQ_BASE}/api/v2/${SALESIQ_SCREEN_NAME}/conversations/${numId}/messages`,
      { headers }
    );
    return res.data?.data || [];
  } catch (err) {
    log('ERROR', 'Failed to read SalesIQ messages', err.response?.data || err.message);
    return [];
  }
}

async function getConversationStatus(numId) {
  try {
    const headers = await salesiqHeaders();
    const res = await axios.get(
      `${SALESIQ_BASE}/api/v2/${SALESIQ_SCREEN_NAME}/conversations/${numId}`,
      { headers }
    );
    return res.data?.data;
  } catch (err) {
    log('ERROR', 'Failed to get conversation status', err.response?.data || err.message);
    return null;
  }
}

// =======================================================
// Agent Reply Polling
// =======================================================

async function pollOperatorReplies() {
  try {
    // Get all active agent sessions
    const { data: sessions } = await supabase
      .from('conversation_routing')
      .select('wa_id, salesiq_chat_id, salesiq_visitor_id, last_activity, handed_off_at')
      .eq('mode', 'agent')
      .not('salesiq_visitor_id', 'is', null);

    if (!sessions || sessions.length === 0) return;

    for (const session of sessions) {
      const { wa_id, salesiq_chat_id: siqId, salesiq_visitor_id: numId, last_activity, handed_off_at } = session;

      // Check for 30-min inactivity timeout
      const lastAct = new Date(last_activity).getTime();
      if (Date.now() - lastAct > AGENT_TIMEOUT_MS) {
        log('INFO', `Agent session timed out for ${wa_id}`);
        if (siqId) prevSalesiqConv.set(wa_id, { siqId, numId });
        await setRouting(wa_id, { mode: 'bot', agent_name: null, salesiq_chat_id: null, salesiq_visitor_id: null });
        lastSeenMsgSeq.delete(wa_id);
        agentPickedUp.delete(wa_id);
        await sendWhatsAppMessage(wa_id, "Your agent session has timed out. You're now back with our AI assistant. How can I help?");
        continue;
      }

      // Check for agent pickup timeout (no response within configured seconds)
      if (handed_off_at && !agentPickedUp.get(wa_id)) {
        const handedOffTime = new Date(handed_off_at).getTime();
        if (Date.now() - handedOffTime > AGENT_PICKUP_TIMEOUT_MS) {
          log('INFO', `Agent pickup timeout for ${wa_id} (${Math.round((Date.now() - handedOffTime) / 1000)}s since handoff)`);
          if (siqId) prevSalesiqConv.set(wa_id, { siqId, numId });
          await setRouting(wa_id, { mode: 'bot', agent_name: null, salesiq_chat_id: null, salesiq_visitor_id: null });
          lastSeenMsgSeq.delete(wa_id);
          agentPickedUp.delete(wa_id);
          await sendWhatsAppMessage(wa_id, "Unfortunately the agent is not able to assist you right now. You're back with our AI assistant. How can I help?");
          continue;
        }
      }

      // Check conversation status
      const convStatus = await getConversationStatus(numId);
      if (convStatus) {
        const stateKey = convStatus.chat_status?.state_key;
        if (stateKey === 'closed' || stateKey === 'ended' || stateKey === 'completed') {
          log('INFO', `SalesIQ conversation closed for ${wa_id}`);
          prevSalesiqConv.delete(wa_id); // conversation confirmed closed, no reconnection
          await setRouting(wa_id, { mode: 'bot', agent_name: null, salesiq_chat_id: null, salesiq_visitor_id: null });
          lastSeenMsgSeq.delete(wa_id);
          agentPickedUp.delete(wa_id);
          await sendWhatsAppMessage(wa_id, "Your agent session has ended. You're now back with our AI assistant. Is there anything else I can help with?");
          continue;
        }
      }

      // Get messages and find new operator replies
      const messages = await getOperatorMessages(numId);
      const lastSeen = lastSeenMsgSeq.get(wa_id) || '0';

      const newOperatorMsgs = messages.filter(m =>
        m.sender?.type === 'operator' &&
        !m.sender?.is_bot &&
        m.type === 'text' &&
        m.sequence_id > lastSeen
      );

      let handbackTriggered = false;
      for (const msg of newOperatorMsgs) {
        const text = msg.message?.text;
        // Update last seen
        if (msg.sequence_id > (lastSeenMsgSeq.get(wa_id) || '0')) {
          lastSeenMsgSeq.set(wa_id, msg.sequence_id);
        }
        if (text) {
          // Check for handback trigger phrase
          if (text.toLowerCase().includes(HANDBACK_TRIGGER)) {
            log('INFO', `Handback triggered by agent for ${wa_id}`);
            if (siqId) prevSalesiqConv.set(wa_id, { siqId, numId });
            await setRouting(wa_id, { mode: 'bot', agent_name: null, salesiq_chat_id: null, salesiq_visitor_id: null });
            lastSeenMsgSeq.delete(wa_id);
            agentPickedUp.delete(wa_id);
            await sendWhatsAppMessage(wa_id, "You've been reconnected with our AI assistant. How can I help?");
            handbackTriggered = true;
            break;
          }
          log('INFO', `Relaying operator message to ${wa_id}: ${text.substring(0, 50)}...`);
          await sendWhatsAppMessage(wa_id, text);
        }
      }

      // Update last activity if there were new messages (and no handback)
      if (!handbackTriggered && newOperatorMsgs.length > 0) {
        agentPickedUp.set(wa_id, true);
        await setRouting(wa_id, { last_activity: new Date().toISOString() });
      }
    }
  } catch (err) {
    log('ERROR', 'Poll error', err.message);
  }
}

// =======================================================
// Routes
// =======================================================

// Meta webhook verification
app.get('/webhook', (req, res) => {
  const mode = req.query['hub.mode'];
  const token = req.query['hub.verify_token'];
  const challenge = req.query['hub.challenge'];

  if (mode === 'subscribe' && token === META_VERIFY_TOKEN) {
    log('INFO', 'Webhook verified');
    return res.status(200).send(challenge);
  }
  log('WARN', 'Webhook verification failed', { mode, token });
  return res.sendStatus(403);
});

// n8n WhatsApp Trigger webhook verification - accept any verify token
// n8n registers callback as WEBHOOK_URL/webhook/<id>/webhook (double webhook path)
app.get('/webhook/:webhookId', (req, res) => {
  const mode = req.query['hub.mode'];
  const challenge = req.query['hub.challenge'];

  if (mode === 'subscribe' && challenge) {
    log('INFO', `n8n webhook verified at /webhook/${req.params.webhookId}`);
    return res.status(200).send(challenge);
  }
  return res.sendStatus(403);
});

// Handle the double-webhook path that n8n WhatsApp Trigger registers with Meta
app.get('/webhook/:webhookId/webhook', (req, res) => {
  const mode = req.query['hub.mode'];
  const challenge = req.query['hub.challenge'];

  if (mode === 'subscribe' && challenge) {
    log('INFO', `n8n webhook verified at /webhook/${req.params.webhookId}/webhook`);
    return res.status(200).send(challenge);
  }
  return res.sendStatus(403);
});

app.post('/webhook/:webhookId/webhook', handleIncomingWebhook);

// Incoming WhatsApp messages (handle both /webhook and /webhook/<id>)
async function handleIncomingWebhook(req, res) {
  res.sendStatus(200);

  try {
    const entry = req.body?.entry?.[0];
    const changes = entry?.changes?.[0];
    const value = changes?.value;

    if (!value) return;

    // Status updates (read receipts etc) - always forward to n8n
    if (value.statuses && !value.messages) {
      await forwardToN8n(req);
      return;
    }

    const messages = value.messages;
    if (!messages || !messages.length) {
      await forwardToN8n(req);
      return;
    }

    const waId = value.contacts?.[0]?.wa_id || messages[0]?.from;
    if (!waId) {
      await forwardToN8n(req);
      return;
    }

    // Check routing
    const routing = await getRouting(waId);

    if (routing?.mode === 'agent') {
      // Check for timeout
      const lastActivity = new Date(routing.last_activity).getTime();
      if (Date.now() - lastActivity > AGENT_TIMEOUT_MS) {
        log('INFO', `Agent session timed out for ${waId}, reverting to bot`);
        if (routing.salesiq_chat_id) prevSalesiqConv.set(waId, { siqId: routing.salesiq_chat_id, numId: routing.salesiq_visitor_id });
        await setRouting(waId, { mode: 'bot', agent_name: null, salesiq_chat_id: null, salesiq_visitor_id: null });
        lastSeenMsgSeq.delete(waId);
        agentPickedUp.delete(waId);
        await sendWhatsAppMessage(waId, "Your agent session has timed out. You're now back with our AI assistant. How can I help?");
        await forwardToN8n(req);
        return;
      }

      // Forward message to SalesIQ
      const text = extractMessageText(messages);
      if (text && routing.salesiq_chat_id) {
        const result = await sendToSalesIQ(routing.salesiq_chat_id, text);
        if (result.conversationEnded) {
          // SalesIQ conversation was closed - auto-handback to bot
          log('INFO', `SalesIQ conversation ended for ${waId}, auto-handback to bot`);
          prevSalesiqConv.delete(waId); // conversation confirmed ended, no reconnection
          await setRouting(waId, { mode: 'bot', agent_name: null, salesiq_chat_id: null, salesiq_visitor_id: null });
          lastSeenMsgSeq.delete(waId);
          agentPickedUp.delete(waId);
          await sendWhatsAppMessage(waId, "Your agent session has ended. You're now back with our AI assistant. Is there anything else I can help with?");
          await forwardToN8n(req);
          return;
        }
        await setRouting(waId, { last_activity: new Date().toISOString() });
      }
      log('INFO', `Agent mode: forwarded message from ${waId} to SalesIQ`);
    } else {
      // Bot mode - forward to n8n
      await forwardToN8n(req);
    }
  } catch (err) {
    log('ERROR', 'Error processing webhook', err.message);
  }
}

app.post('/webhook', handleIncomingWebhook);
app.post('/webhook/:webhookId', handleIncomingWebhook);

// n8n requests live agent handoff
app.post('/handoff', async (req, res) => {
  const { wa_id, customer_name, context_summary } = req.body;

  if (!wa_id) {
    return res.status(400).json({ success: false, message: 'wa_id is required' });
  }

  log('INFO', `Handoff requested for ${wa_id}`);

  // Check agent availability via SalesIQ
  const { available, agents } = await checkAgentAvailability();

  if (!available) {
    log('INFO', 'No agents available');
    return res.json({
      success: false,
      agent_available: false,
      message: 'No agents are currently online'
    });
  }

  const agentName = agents[0]?.nick_name || agents[0]?.first_name || 'Agent';

  // Check for reconnectable previous SalesIQ conversation
  const prev = prevSalesiqConv.get(wa_id);
  if (prev && prev.numId) {
    try {
      const status = await getConversationStatus(prev.numId);
      const stateKey = status?.chat_status?.state_key;
      if (stateKey && stateKey !== 'closed' && stateKey !== 'ended' && stateKey !== 'completed') {
        // Previous conversation is still open - try to reconnect!
        log('INFO', `Reconnecting ${wa_id} to previous SalesIQ conversation ${prev.siqId?.substring(0, 20)}...`);
        prevSalesiqConv.delete(wa_id);

        // Send reconnection context to the existing SalesIQ thread
        const reconnectResult = await sendToSalesIQ(prev.siqId, `--- Customer has returned ---\n${context_summary || 'Customer requested to speak with a human agent again.'}`);

        // If conversation was actually ended (error 6001), fall through to create new
        if (reconnectResult.conversationEnded) {
          log('INFO', `Previous SalesIQ conversation for ${wa_id} was ended (6001), creating new one`);
          // Fall through to create new conversation below
        } else {
          // Switch back to agent mode with the same conversation
          await setRouting(wa_id, {
            mode: 'agent',
            agent_name: agentName,
            context_summary,
            salesiq_chat_id: prev.siqId,
            salesiq_visitor_id: prev.numId,
            handed_off_at: new Date().toISOString()
          });

          // Re-initialize tracking
          agentPickedUp.set(wa_id, false);
          try {
            const existingMsgs = await getOperatorMessages(prev.numId);
            const maxSeq = existingMsgs.reduce((max, m) =>
              m.sequence_id > max ? m.sequence_id : max, '0');
            lastSeenMsgSeq.set(wa_id, maxSeq);
          } catch (err) {
            lastSeenMsgSeq.set(wa_id, '1');
          }

          log('INFO', `Reconnection complete for ${wa_id}, agent: ${agentName}, SalesIQ conv: ${prev.siqId?.substring(0, 20)}...`);

          return res.json({
            success: true,
            agent_available: true,
            agent_name: agentName,
            salesiq_conversation_id: prev.numId,
            reconnected: true
          });
        }
      } else {
        // Previous conversation is closed — clean up and create new
        log('INFO', `Previous SalesIQ conversation for ${wa_id} is ${stateKey || 'unknown'}, creating new one`);
        prevSalesiqConv.delete(wa_id);
      }
    } catch (err) {
      log('WARN', `Error checking previous conversation for ${wa_id}, creating new one`, err.message);
      prevSalesiqConv.delete(wa_id);
    }
  }

  // Fetch conversation history and build concise summary
  const chatHistory = await getChatHistory(wa_id, 10);
  const handoffSummary = formatHandoffSummary(chatHistory, customer_name, context_summary);
  log('INFO', `Fetched ${chatHistory.length} chat history messages for ${wa_id}`);

  // Create SalesIQ conversation with the AI summary as the question
  const conv = await createSalesIQConversation(wa_id, customer_name, context_summary);

  if (!conv) {
    log('ERROR', 'Failed to create SalesIQ conversation');
    return res.json({
      success: false,
      agent_available: true,
      message: 'Failed to create agent conversation'
    });
  }

  // Send concise summary to SalesIQ so the agent has context
  if (conv.siqId) {
    await new Promise(resolve => setTimeout(resolve, 500));
    await sendToSalesIQ(conv.siqId, handoffSummary);
  }

  // Switch to agent mode
  await setRouting(wa_id, {
    mode: 'agent',
    agent_name: agentName,
    context_summary,
    salesiq_chat_id: conv.siqId,
    salesiq_visitor_id: conv.numId,
    handed_off_at: new Date().toISOString()
  });

  // Initialize message tracking and pickup state
  agentPickedUp.set(wa_id, false);
  // Set high-water mark so we don't replay system messages or the history message
  if (conv.numId) {
    try {
      const existingMsgs = await getOperatorMessages(conv.numId);
      const maxSeq = existingMsgs.reduce((max, m) =>
        m.sequence_id > max ? m.sequence_id : max, '0');
      lastSeenMsgSeq.set(wa_id, maxSeq);
    } catch (err) {
      lastSeenMsgSeq.set(wa_id, '1');
    }
  } else {
    lastSeenMsgSeq.set(wa_id, '1');
  }

  log('INFO', `Handoff complete for ${wa_id}, agent: ${agentName}, history: ${chatHistory.length} msgs, SalesIQ conv: ${conv.siqId?.substring(0, 20)}...`);

  return res.json({
    success: true,
    agent_available: true,
    agent_name: agentName,
    salesiq_conversation_id: conv.numId
  });
});

// Manual handback to bot mode
app.post('/handback', async (req, res) => {
  const { wa_id } = req.body;

  if (!wa_id) {
    return res.status(400).json({ success: false, message: 'wa_id is required' });
  }

  // Preserve previous conversation for potential reconnection
  const routing = await getRouting(wa_id);
  if (routing?.salesiq_chat_id) {
    prevSalesiqConv.set(wa_id, { siqId: routing.salesiq_chat_id, numId: routing.salesiq_visitor_id });
  }

  await setRouting(wa_id, {
    mode: 'bot',
    agent_name: null,
    salesiq_chat_id: null,
    salesiq_visitor_id: null
  });

  lastSeenMsgSeq.delete(wa_id);
  agentPickedUp.delete(wa_id);
  await sendWhatsAppMessage(wa_id, "You've been reconnected with our AI assistant. How can I help?");

  log('INFO', `Handback to bot mode for ${wa_id}`);
  return res.json({ success: true });
});

// SalesIQ webhook endpoint (for real-time notifications if webhooks are configured)
app.head('/salesiq-webhook', (req, res) => {
  res.sendStatus(200);
});

app.post('/salesiq-webhook', async (req, res) => {
  res.sendStatus(200);

  try {
    const event = req.body;
    log('INFO', 'SalesIQ webhook received', event);

    // Handle operator reply event
    if (event?.event_type === 'conversation.operator.replied') {
      // This will be handled by polling, but log it
      log('INFO', 'Operator replied event received');
    }

    // Handle conversation completed
    if (event?.event_type === 'conversation.completed') {
      log('INFO', 'Conversation completed event received');
    }
  } catch (err) {
    log('ERROR', 'Error processing SalesIQ webhook', err.message);
  }
});

// Health check
app.get('/health', (req, res) => {
  res.json({
    status: 'ok',
    mode: 'wa-router-salesiq-bridge',
    salesiq_account: SALESIQ_SCREEN_NAME,
    timestamp: new Date().toISOString()
  });
});

// Status endpoint
app.get('/status', async (req, res) => {
  const { data } = await supabase
    .from('conversation_routing')
    .select('wa_id, mode, agent_name, salesiq_visitor_id, handed_off_at, last_activity')
    .eq('mode', 'agent');
  res.json({
    active_agent_sessions: data?.length || 0,
    sessions: data || [],
    salesiq_account: SALESIQ_SCREEN_NAME
  });
});

// Redirect /agent to SalesIQ operator console
app.get('/agent', (req, res) => {
  res.redirect(`${SALESIQ_BASE}/${SALESIQ_SCREEN_NAME}/`);
});

// =======================================================
// Start Server & Polling
// =======================================================

app.listen(PORT, () => {
  log('INFO', `WA Router started on port ${PORT}`);
  log('INFO', `Forwarding bot messages to ${N8N_WEBHOOK_URL}${N8N_WEBHOOK_PATH}`);
  log('INFO', `SalesIQ bridge: ${SALESIQ_BASE} / ${SALESIQ_SCREEN_NAME}`);
  log('INFO', `Agent console: ${SALESIQ_BASE}/${SALESIQ_SCREEN_NAME}/`);

  // Start polling for operator replies every 5 seconds
  setInterval(pollOperatorReplies, 5000);
  log('INFO', 'Operator reply polling started (every 5s)');
});
