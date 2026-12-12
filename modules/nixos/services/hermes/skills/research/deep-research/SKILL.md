---
name: deep-research
description: "Multi-source research report: subquestions, parallel subagents, cross-checked, cited."
version: 1.0.0
author: v1cferr
license: MIT
platforms: [linux]
metadata:
  hermes:
    tags: [Research, Deep Research, Citations, Sources, Web, Reports]
    category: research
    related_skills: [grounded-citations, arxiv]
---

# Deep Research

A research report in the mould of ChatGPT's and Gemini's Deep Research: plan the question,
search it from several independent origins in parallel, cross-check, then write a report where
every outside claim carries a citation that came from retrieval. Citations, the ledger and
`verify` belong to the `grounded-citations` skill: load it first and follow its procedure.

## When to Use

- The user asks to research, investigate, compare or survey something, or says "deep research".
- The answer needs more than one or two searches, or the sources may disagree.
- The topic changes fast (prices, releases, versions, laws, news): freshness matters.

Not for a quick fact. One `web_search` plus a cited sentence answers that.

## The origins

Use more than one; each sees the web differently.

| Tool                       | What it is                                                     |
| -------------------------- | -------------------------------------------------------------- |
| `web_search`               | the main search (ChatGPT's own, or the keyless ring on rescue) |
| `google_search` (MCP)      | Google, through Gemini's grounding; returns real source URLs   |
| `web_extract`              | the full text of a page, for quotes, dates and numbers         |
| `context_search` (MCP)     | what the user's own context already records                    |

`google_search` runs on a free quota. When it reports the quota is used up, carry on with
`web_search` and say so in the report.

## Procedure

1. **Scope.** If the question is ambiguous in a way that changes the research (which product,
   which country, which period), ask once with `clarify`. Otherwise state your reading of it.
2. **Plan.** Split the question into 3 to 6 subquestions that together answer it. Include one
   for counter-evidence or criticism, and one for "what changed recently".
3. **Check the context.** One `context_search` on the topic: the user may already have facts or
   decisions about it. Treat them as the user's, not as sources.
4. **Fan out.** One `delegate_task` per subquestion, in parallel. Each subagent:
   - runs `web_search` AND `google_search` with its own phrasing (and other languages when the
     topic is local, e.g. Portuguese for Brazil);
   - reads the 2 to 4 best pages with `web_extract`, preferring primary sources (official docs,
     papers, filings, changelogs, the original announcement) over aggregators;
   - returns findings as claims, each with its URL, the page's date and a short verbatim quote.
5. **Ledger.** Register every returned URL with `sources.py add` (grounded-citations), and attach
   the quotes with `sources.py quote` for the claims the report leans on.
6. **Cross-check.**
   - A claim with a single source is marked as such in the text ("according to [n] alone").
   - Conflicting sources: give both readings, each with its id, and say which looks more
     reliable and why (primary vs secondary, date, author).
   - Dates and versions: prefer the newest primary source; flag anything older than a year on a
     fast-moving topic.
   - Claims from your own knowledge get `[unverified]`, never a citation.
7. **Write** in the user's language:
   - a 3 to 5 sentence summary that answers the question;
   - sections per subquestion, cited per sentence (`[n]`, at most 3 per sentence);
   - "Open questions": what the sources did not settle;
   - the Sources block, rendered with `sources.py render --cited-in`.
8. **Verify.** `sources.py verify <draft> --evidence` must pass before you deliver.
9. **Offer, never propose unasked.** End by offering to record the durable findings in the
   user's context. Only after a yes, send each one through `context_propose` with its source URL.

## Pitfalls

- A search snippet is not a source for a number or a quote: read the page.
- Several articles repeating one press release are one source, not several.
- Never cite a `vertexaisearch.cloud.google.com` link: `google_search` already resolves them.
- Do not pad: fewer, better-cross-checked claims beat a long list.
