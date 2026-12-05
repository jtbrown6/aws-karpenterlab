Yes—what you ran into has a very specific cause. When you give an LLM a detailed engineering prompt with 20+ constraints (like [karpenter-aws-weekendlab.md](file:///Users/jbrown/Documents/github/aws-karpenterlab/karpenter-aws-weekendlab.md)), its default instinct is **"compliance stuffing"**: it tries to prove it obeyed every single bullet by cramming choppy, flashcard-style facts into every paragraph, mixing CLI commands with definitions, and answering side notes from your prompt out of nowhere.

You can paste the block below straight onto the end of your prompt (or send it right after the model generates a stiff first draft) to force it out of that mode.

---

### Drop-in Prompt Block (Paste at the end of your prompt, or as a follow-up rewrite pass)

```markdown
## Writing Style, Structure, and Tone Rules (Strict)

Before writing—or as a rewrite pass on your draft—enforce all of the following editorial rules:

1. **Separate the "Whiteboard Walkthrough" from the "Runbook":**
   - Never mix conceptual explanations into the middle of CLI runbooks.
   - Put the conceptual guide first (or in its own file) with **zero setup commands to execute**. By the end of reading it, I should understand the full mental model, why each tool is here, and how the key files in the repo connect to each other—before I ever touch a terminal. Put step-by-step commands, preflight checks, and teardown in a separate Runbook.

2. **Write like a sharp coworker at a whiteboard, not a glossary or compliance checklist:**
   - **No upfront vocabulary dumps or definition lists.** Never open with a "Terminology" or "Who owns what?" glossary. Introduce technical terms (CRDs, state files, controllers, configs) naturally inside the story at the exact moment they solve a problem.
   - **No staccato "fact-stuffing."** Do not string together disconnected 6-word textbook definitions just to check off constraints from my prompt. Use conversational transitions so every paragraph flows from the one before it.

3. **Lead with the problem and the "Wait, why not just use X?" contrast:**
   - Start with a concrete scenario (e.g., following one packet, one unschedulable pod, or one pull request end-to-end).
   - Anticipate obvious engineering questions inline (*"Wait—doesn't an Auto Scaling Group already do this?"* or *"If Karpenter launches nodes dynamically, why is Terraform still here?"*) and explain the **operational pain point** of the old way before explaining how the new tool works.

4. **Trace real files as a chain of handoffs, not a directory listing:**
   - Don't just list filenames and what they "own." Walk through how an actual change travels through the repo (e.g., which small settings file I edit in a PR → which wrapper/module reads it → which webhook/config file routes it → what changes in the live system). Include small collapsible or inline snippets of the glue files if helpful.

5. **Zero "prompt ghosts" (write so it reads cleanly cold 6 months from now):**
   - Never reference our chat or phrases from my prompt that haven't been introduced on the page (no *"to answer your IAM question"*, no quoting prompt instructions, and no random one-sentence disclaimers about out-of-scope hardware like GPUs unless you give the 1-sentence context for why a reader would care).

6. **State cause-and-effect directly—stop hedging with "can":**
   - Don't write *"Controller X can mark the object Drifted and can launch a replacement."* State what the system **does** deterministically (*"Controller X marks the object Drifted, launches a replacement, drains the old node, and terminates it"*), and then explicitly name the gates or budgets that pause or block it.

7. **Skip boilerplate version matrices and cost math in the conceptual guide:**
   - Keep version pins in lockfiles/preflight scripts unless a version difference changes how the architecture works.
```

---

### Pro-tip for getting the best result out of that other model
Even with great style instructions, models write **much** better prose when they aren't simultaneously trying to debug 15 Terraform/Bash files in the same response. If you:
1. Let it generate and verify the **code + runbook** first, and then
2. Send **one dedicated follow-up message** with just the block above (*"Now write the standalone conceptual guide for this repo following these exact rules"*),

it can spend 100% of its attention on narrative flow instead of juggling HCL syntax and prose at the same time.
