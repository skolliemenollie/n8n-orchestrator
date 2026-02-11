# Workflow Improvement Plan

*Support Agent & Upload Documents Workflows*

---

## Priority 1: Critical Fixes (Do Now)

### 1.1 Fix Upload Documents Workflow Reference
**Issue**: Support Agent calls workflow ID `u57j6JOE1AKZiNIn` but actual ID is `bLANJRMfNJGOnIQ6mr9Qi`
**Fix**: Update the "Call 'Upload Documents'" tool node with correct workflow ID
**Impact**: Document uploads currently fail silently

### 1.2 Remove Exposed Token from Sticky Note
**Issue**: Meta access token visible in Sticky Note4
**Fix**: Delete the sticky note content or remove the token
**Impact**: Security risk if workflow exported/shared

### 1.3 Handle Unconnected Message Types
**Issue**: Voice, Document, Interactive paths are dead ends
**Fix for now**: Route to a "Not Supported" response:
- Voice: "Please type your message - voice notes are not yet supported"
- Document: Route to same image handling (can be analyzed)
- Interactive: Handle list/button responses

---

## Priority 2: Architecture Improvements

### 2.1 Separate Proactive vs General Chat Flows

**Current Problem**: Same agent handles both template button responses (case-based) and general greetings

**Proposed Flow**:
```
WhatsApp Trigger
      ↓
Input Normalizer (text/button/image)
      ↓
Context Router
   ├── Has button payload (case_id)? → Case Resolution Flow
   └── No payload? → General Support Flow
```

### 2.2 Simplify System Prompt

**Current**: ~400 lines of instructions in one prompt
**Proposed**: Break into focused sections:
- Core persona (50 lines)
- Tool usage examples (separate doc)
- Dynamic context injection based on flow

### 2.3 Use Interactive Buttons for Menus

**Current**: Plain text numbered menu
**Proposed**: WhatsApp Interactive Button Message with 3 options

---

## Priority 3: New System Prompt Structure

### Main Agent Prompt (Simplified)

```markdown
## Role
You are Karri's WhatsApp Support Assistant. You help parents with:
- Billing issues (subscription payments)
- KYC verification (ID document upload)
- General questions about Karri and the Karri Card

## Context
- User's WhatsApp ID: {{WA_ID}}
- User's Name: {{FIRST_NAME}} {{LAST_NAME}} (from Zoho lookup)
- Active Case: {{CASE_ID}} (if any)

## Tools Available
1. **Zoho_CRM_Agent** - Search/update contacts and cases
2. **Upload_Documents** - Upload ID documents to cases

## Response Guidelines
- Keep responses concise and friendly
- Use bullet points for instructions
- Always confirm before closing cases
```

### Knowledge Base Integration
Inject relevant sections from `karri-knowledge-base.md` based on detected intent.

---

## Priority 4: Improved Message Routing

### Proposed Switch Node Logic

| Input Type | Condition | Route To |
|------------|-----------|----------|
| `button` | Has payload with case_id | Case Resolution |
| `text` | Contains greeting (hi/hello/help) | Welcome + Menu |
| `text` | General question | Support Agent |
| `image` | Any | Image Analysis → Agent |
| `interactive` | button_reply | Handle based on button ID |
| `interactive` | list_reply | Handle based on list selection |
| `audio` | Any | "Voice not supported" message |
| `document` | Any | Document Analysis → Agent |

---

## Priority 5: Interactive Menu Implementation

### Welcome Message (New User or Greeting)

```json
{
  "type": "interactive",
  "interactive": {
    "type": "button",
    "body": {
      "text": "Hi {{name}}! Welcome to Karri Support. How can I help you today?"
    },
    "action": {
      "buttons": [
        {"type": "reply", "reply": {"id": "menu_billing", "title": "Billing Issue"}},
        {"type": "reply", "reply": {"id": "menu_kyc", "title": "Upload ID"}},
        {"type": "reply", "reply": {"id": "menu_general", "title": "General Help"}}
      ]
    }
  }
}
```

### After Case Resolution

```json
{
  "type": "interactive",
  "interactive": {
    "type": "button",
    "body": {
      "text": "Is there anything else I can help you with?"
    },
    "action": {
      "buttons": [
        {"type": "reply", "reply": {"id": "close_yes", "title": "No, all done"}},
        {"type": "reply", "reply": {"id": "close_no", "title": "Yes, more help"}}
      ]
    }
  }
}
```

---

## Implementation Order

### Phase 1: Quick Fixes (COMPLETED 2026-02-07)
- [x] Fix Upload Documents workflow reference
- [x] Remove exposed token (Sticky Note4 removed)
- [x] Add voice handler ("please type your message")
- [x] Add document handler (routes to AI agent)
- [x] Simplified system prompts (15,000 → 3,500 chars)
- [x] Added confirmation before case closure
- [x] Added human escalation (creates Escalated case)

### Phase 2: Flow Separation (COMPLETED 2026-02-07)
- [x] Create simplified prompts
- [x] Implement interactive button menus (Send Interactive Menu node)
- [x] Handle interactive button_reply responses
- [ ] Test interactive button flow end-to-end

### Phase 3: Polish (COMPLETED 2026-02-09)
- [x] Add knowledge base to agent context (Billing issues table, KYC issues table, contact info)
- [x] Improve error handling (onError outputs on Send message, Upload Documents nodes)
- [x] Add conversation analytics (Log Analytics + Write to Supabase nodes)
- [x] Integrate Zoho Desk for human escalation (Desk tools in Zoho_CRM_Agent with CRM case fallback)
- [x] Fix Upload Documents payload (schema inputs + $fromAI() expressions)
- [x] Remove stale activeVersion (draft now includes all improvements)

---

## Zoho MCP Tools Needed

Based on current workflow, these tools are used:
- `ZohoCRM_Search_Records` - Find contacts/cases
- `ZohoCRM_Create_Records` - Create contacts
- `ZohoCRM_Update_Records` - Update contacts/cases
- `ZohoCRM_Create_Notes` - Add notes to cases

**May also need**:
- `ZohoCRM_Get_Record` - Get single record by ID
- `ZohoCRM_Upload_Attachment` - If moving doc upload to MCP

---

## User Decisions (Answered 2026-02-07)

1. **Interactive Buttons**: YES - implemented with 3 options (Billing Issue / Upload ID / General Help)
2. **Case closure**: Confirm first before closing
3. **Human escalation**: YES - creates Zoho Desk ticket (currently creates Escalated case in CRM, Desk integration pending)
