# AI Agent - WhatsApp - Zoho - Operational Processes

*Original Client Specification*

---

## 1. Billing Auto Cancellations

### Overview
This process involves handling Karri Card subscriptions that have automatically failed and been cancelled. It requires retrieving failed transaction data, capturing it in a shared Google Sheet, and contacting affected customers via WhatsApp.

### Detailed Steps

#### Data
Data to be sent includes: Date, Karri code, Name, Email, Mobile and Failure reason

#### Create Contacts
- Create a new contact for each customer
- Use the customer's name, email, and mobile number gathered from the data provided

#### Customer Communication
Send a WhatsApp message to each parent informing them of their cancelled Karri card subscription and guiding them on how to resolve the issue

### Common Failure Reasons
- Insufficient funds
- Card blocked
- Payment method expired
- Account closed
- Denied, do not honour
- Invalid transaction
- Transaction not permitted to cardholder
- Exceeds withdrawal limit
- Suspected fraud
- Hot card

### Templates

#### Auto-cancel (Insufficient funds)
> Greetings from the Karri team. We noticed that your monthly subscription payment for the Karri Card was unsuccessful due to insufficient funds. You can update your payment method for your Karri Card monthly subscription directly in your Karri app:
> - Open your Karri app
> - Tap Profile
> - Select Manage Billing and then choose Karri Card
> - Tap Change under Payment Method and follow the prompts

#### Auto-cancel (Card blocked, Account closed, Denied do not honour, Invalid transaction, Transaction not permitted to cardholder, Suspected fraud & Hot card)
> Greetings from the Karri team. We noticed that your monthly subscription payment for the Karri Card was unsuccessful due to your bank card being blocked. You can easily update your payment method for your Karri Card subscription directly in your Karri app:
> - Open your Karri app
> - Tap Profile
> - Select Manage Billing and then choose Karri Card
> - Tap Change under Payment Method and follow the prompts

#### Auto-cancel (Payment method expired)
> Greetings from the Karri team. We noticed that your monthly subscription payment for the Karri Card was unsuccessful due to your bank card having expired. You can easily update your payment method for your Karri Card subscription directly in your Karri app:
> - Open your Karri app
> - Tap Profile
> - Select Manage Billing and then choose Karri Card
> - Tap Change under Payment Method and follow the prompts

#### Auto-cancel (Exceeds withdrawal limit)
> Greetings from the Karri team. It looks like your Karri Card subscription payment didn't go through because your bank card limit was reached. To fix this, please log in to your banking app and update your online limit. Once done, you can update your payment method for your Karri Card subscription directly in your Karri app:
> - Open your Karri app
> - Tap Profile
> - Select Manage Billing and then choose Karri Card
> - Tap Change under Payment Method and follow the prompts

### Button Responses

**"All Good"** - No further assistance required

**"Please Assist"** - Response:
> Thanks for getting back to us. You would simply need to update your payment method for your Karri card subscription on your Karri app. Please follow the steps below:
> - Open your Karri app
> - Tap Profile
> - Select Manage Billing and then choose Karri Card
> - Tap Change under Payment Method and follow the prompts

---

## 2. Billing Failed Payments

### Overview
This process identifies and manages failed billing payment data gathered from the Karri dashboard. The collected data is logged and then used by the Customer Support (CS) team to contact affected parents. This is to be introduced to WhatsApp communication.

### Detailed Steps

#### Data
Data to be sent to you

#### Create Contacts
- Create a new contact for each customer
- Use the customer's name, email, and mobile number gathered from the data provided

#### Customer Communication
Send a WhatsApp message to each parent informing them of their failed Karri card subscription attempt and guiding them on how to resolve the issue before the following debit attempt, resulting in the following deduction to go through successfully

### Common Failure Reasons
- Insufficient funds
- Card blocked
- Payment method expired
- Account closed
- Denied, do not honour
- Invalid transaction
- Transaction not permitted to cardholder
- Exceeds withdrawal limit
- Suspected fraud
- Hot card

### Templates

#### Failed Billing (Insufficient funds)
> Greetings from the Karri team. We noticed that your Karri Card subscription payment didn't go through successfully due to insufficient funds. We'll automatically retry the deduction in 3 days' time and please ensure your payment method is set up accordingly before that time.
> You can update your payment method for your Karri Card monthly subscription directly in your Karri app:
> - Open your Karri app
> - Tap Profile
> - Select Manage Billing and then choose Karri Card
> - Tap Change under Payment Method and follow the prompts

#### Failed Billing (Card blocked, Account closed, Denied do not honour, Invalid transaction, Transaction not permitted to cardholder, Suspected fraud & Hot card)
> Greetings from the Karri team. We noticed that your Karri Card subscription payment didn't go through successfully due to your bank card being blocked. We'll automatically retry the deduction in 3 days' time and please ensure your payment method is set up accordingly before that time.
> You can update your payment method for your Karri Card monthly subscription directly in your Karri app:
> - Open your Karri app
> - Tap Profile
> - Select Manage Billing and then choose Karri Card
> - Tap Change under Payment Method and follow the prompts

#### Failed Billing (Payment method expired)
> Greetings from the Karri team. We noticed that your Karri Card subscription payment didn't go through successfully due to your bank card having expired. We'll automatically retry the deduction in 3 days' time and please ensure your payment method is set up accordingly before that time.
> You can update your payment method for your Karri Card monthly subscription directly in your Karri app:
> - Open your Karri app
> - Tap Profile
> - Select Manage Billing and then choose Karri Card
> - Tap Change under Payment Method and follow the prompts

#### Failed Billing (Exceeds withdrawal limit)
> Greetings from the Karri team. We noticed that your Karri Card subscription payment didn't go through successfully due to your bank card limit being exceeded. We'll automatically retry the deduction in 3 days' time and please ensure your payment method is set up accordingly before that time.
> You would first need to login to your banking app to update your online limit and thereafter, you can update your payment method for your Karri Card monthly subscription directly in your Karri app:
> - Open your Karri app
> - Tap Profile
> - Select Manage Billing and then choose Karri Card
> - Tap Change under Payment Method and follow the prompts

### Button Responses

**"All Good"** - No further assistance required

**"Please Assist" (Insufficient funds)**
> Thanks for getting back to us. You would need to ensure you have available funds on your bank card that is registered as the payment method for the Karri card subscription. You are able to view the registered payment method and update it via your Karri app. Please follow the steps below:
> - Open your Karri app
> - Tap Profile
> - Select Manage Billing and then choose Karri Card
> - Tap Change under Payment Method and follow the prompts

**"Please Assist" (Card blocked, Account closed, Denied do not honour, Invalid transaction, Transaction not permitted to cardholder, Suspected fraud & Hot card)**
> Thanks for getting back to us. You would need to update the payment method for the Karri card subscription, as your previous payment method has been blocked. Please follow the steps below:
> - Open your Karri app
> - Tap Profile
> - Select Manage Billing and then choose Karri Card
> - Tap Change under Payment Method and follow the prompts

**"Please Assist" (Payment method expired)**
> Thanks for getting back to us. You would need to update the payment method for the Karri card subscription, as your previous payment method has expired. Please follow the steps below:
> - Open your Karri app
> - Tap Profile
> - Select Manage Billing and then choose Karri Card
> - Tap Change under Payment Method and follow the prompts

**"Please Assist" (Exceeds withdrawal limit)**
> Thanks for getting back to us. You would need to ensure your online limit on your bank card has been set accordingly so your Karri card subscription can be debited successfully.
> You are able to view the registered payment method and update it via your Karri app. Please follow the steps below:
> - Open your Karri app
> - Tap Profile
> - Select Manage Billing and then choose Karri Card
> - Tap Change under Payment Method and follow the prompts

---

## 3. KYC Salvage

### Overview
This process identifies customers who failed the Know Your Customer (KYC) verification and reach out to them to complete the onboarding so a Karri card can be ordered or activated. It uses data from both SmileID and the Karri Dashboard.

### Detailed Steps

#### Access KYC Data
Able to do a CSV pull with all data needed from SmileID

#### Create Contacts
Add each failed KYC customer as a contact

#### Send WhatsApp Messages
Send individual WhatsApp messages to parents whose KYC failed. The messages typically inform them about the failure reason and guide them on submitting documents or retrying the KYC process.

### Common KYC Failure Reasons
- No Face Match
- Selfie image unusable
- Spoof Detected
- ID Authority image not available
- ID Issuer Unavailable
- Person must be above 18 and not older than 99
- The field ID Number is invalid

### Templates

#### Failed KYC (ID Authority image not available)
> Thank you for being a valued Karri customer. Unfortunately, we weren't able to complete your onboarding for the Karri Card digitally. However, all we need is a picture of your South African ID document to finalise your profile verification.
> Please email a clear picture of your SA ID to support@karri.co.za

#### Failed KYC (Person must be above 18 and not older than 99)
> Thank you for being a valued Karri customer. Unfortunately, we weren't able to complete your verification for the Karri Card, as the selfie you submitted appears to be of your child.
> We've now reset your Karri Card verification on your Karri app. Please log in and retry the process by following the prompts to take a new selfie of yourself as the parent.

#### Failed KYC (Selfie image unusable, No Face Match, Spoof Detected)
> Thank you for being a valued Karri customer. Unfortunately, we weren't able to complete your verification for the Karri Card as we are unable to verify the selfie you submitted. We've now reset your Karri Card verification on your Karri app. Please log in and retry the process by following the prompts to take a new selfie of yourself as the parent.

#### Failed KYC (The field IdNumber is invalid)
> Thank you for being a valued Karri customer. Unfortunately, we weren't able to complete your verification for the Karri Card as we are unable to verify the ID number you submitted. We've now reset your Karri Card verification on your Karri app. Please log in and retry the process by following the prompts to input your ID number and take a new selfie of yourself to complete your verification.

### Responses

Generally, the responses on WhatsApp would be either the forwarding of an ID document or an acknowledgement of the message. In most cases, the customer would send their ID document or retry KYC. Once ID document is received, a manual verification is completed.

#### KYC completed (Order a card)
> Thank you for providing us with your ID document.
> Please note that your manual verification has been completed. You will now be able to order your Karri card under the "Cards" tab on your Karri app.

#### KYC completed (Activate a card)
> Thank you for providing us with your ID document.
> Please note that your manual verification has been completed. You will now be able to activate your child's Karri card under the "Cards" tab on your Karri app and begin transacting.

---

## 4. Additional Features (Added by SFU1)

### ID Document Upload & Verification
- User can upload ID document (passport, drivers license) via WhatsApp
- OpenAI Vision analyzes the document
- Extracts: Full Name, DOB, ID Number, Document Type, etc.
- Compares against user's Zoho CRM Contact record
- If matched: uploads ID as attachment to the Case
- Sensitive data - requires trust verification layer

### Current Process Flow
1. **CSV Import** - Karri sends CSV with issues (Failed Billing, Failed Onboarding, etc.)
2. **Contact Check** - "Find Cases and Send Template" workflow checks if user exists in Zoho CRM, creates if not
3. **Case Creation** - Creates Cases with Status = "New"
4. **WhatsApp Outreach** - Sends templates with Quick Reply buttons (payload = Case ID)
5. **Logging** - Adds notes to Case, updates Supabase chat history
6. **Status Update** - Changes Case status to "In Progress"
7. **User Response** - User receives WhatsApp, clicks "All Good" or "Please Assist"
8. **Conversation Flow** - Response determines next steps and Zoho updates

### Data Storage
- **Zoho CRM**: Contacts, Cases, Notes, Attachments
- **Supabase (Postgres)**: Chat history for conversation memory

### Future Vision
- General assistant for Karri clients (beyond app issues)
- Knowledge base support
- Sales and operations assistance
- Expandable skills over time
