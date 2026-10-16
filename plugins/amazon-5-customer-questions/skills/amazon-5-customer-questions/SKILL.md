---
name: amazon-5-customer-questions
description: Use when given context docs (PRDs, briefs, research, specs) and asked to produce a customer-centric framing of a product or feature using Amazon's 5 Customer Questions format. Use when needing to validate customer focus before building or pitching.
---

# Amazon 5 Customer Questions

## Overview

Amazon's 5 Customer Questions is a working-backwards framework that forces product clarity by anchoring every decision to the customer. The output is a pithy, opinionated markdown document — not a sanitised FAQ. Each answer should be sharp enough to kill bad ideas and focus good ones.

## Process

### Step 1: Ingest context docs

Read all provided documents. Note:
- Stated audience / user personas
- Pain points mentioned or implied
- Any data, metrics, or research cited
- Described workflows or journeys

### Step 2: Ask clarifying questions (if gaps exist)

Before writing, ask **only** questions that would materially change an answer. Group them in one message. Do not ask for information already inferable from context.

Common gaps worth asking about:
- Who specifically is the primary customer (role, seniority, context)?
- Is there any usage data, support tickets, or research not in the docs?
- What does success look like in 6 months?

If context is sufficient, skip directly to Step 3.

### Step 3: Write the 5 Customer Questions doc

Output a markdown file with the structure below. Each answer must be:
- **Pithy** — 2–5 sentences max per question
- **Opinionated** — take a position, don't hedge
- **Customer-grounded** — cite evidence from context docs where possible

---

## Output Template

```markdown
# [Product / Feature Name]: 5 Customer Questions

## 1. Who is the customer?
[Specific audience — role, context, what they're trying to accomplish. Not "users". Name the person.]

## 2. What is the customer problem or opportunity?
[The pain point or unmet need. What is broken, slow, risky, or missing in their life today? Be concrete.]

## 3. What is the most important customer benefit?
[The single most valuable thing this delivers. One benefit, stated plainly. Not a list.]

## 4. How do you know what customers want or need?
[Evidence: quotes, tickets, research, data, analogous products. If weak, say so honestly.]

## 5. What does the customer experience look like?
[Walk through the key moment: what does the customer do, see, and feel? One short narrative or 3–5 step journey.]
```

---

## Quality Bar

A strong doc has:
- A customer you could call by name or title (not "users" or "stakeholders")
- A problem specific enough to be provably solved or not
- One benefit, not three hedged options
- Evidence that isn't just "we believe" or "we assume"
- A journey specific enough to reveal design constraints

A weak doc hedges every sentence, lists multiple benefits, calls the customer "users", and has no evidence.

## Common Mistakes

| Mistake | Fix |
|---|---|
| Customer = "all users" | Pick the primary persona. Others are secondary. |
| Benefit = feature list | One outcome the customer cares about |
| Evidence = "we think" | Find a support ticket, quote, metric, or analogy |
| Journey = vague flow | Write "Sarah opens the app and sees..." not "user navigates to..." |
| 5 hedged paragraphs | Cut to 2–4 sharp sentences per question |
