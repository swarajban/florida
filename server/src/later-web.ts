import { loadBuffer } from 'cheerio'
import { DefuddleClass as Defuddle } from 'defuddle/node'
import { parseHTML } from 'linkedom'
import {
  blockedReaderText, noReaderText, readerDate, readerHref, readerText, readyReaderText,
} from './later-reader.js'
import type { ReaderBlock, ReaderContent, ReaderRun } from './later-reader.js'

const chrome = [
  'style', 'noscript', 'template', 'nav', 'footer', 'aside', 'form', 'button', 'dialog',
  'figure', 'figcaption', 'img', 'svg', 'picture', 'video', 'audio', 'iframe', 'embed', 'object', 'canvas', '[class$="_figureGroup"]',
  '[hidden]', '[aria-hidden="true"]', '[role="navigation"]', '[role="complementary"]', '[role="dialog"]',
  '.caption', '.image-caption', '.wp-caption', '.footnote-backref', 'a[role="doc-backlink"]',
  '.related-posts', '.recommended-posts', '.share-buttons', '.newsletter-signup', '.subscribe-form',
  '.advertisement', '.ad-container', '.sponsored-content', '[data-ad-slot]', '.comments',
].join(',')
const wall = [
  '#paywall', '.paywall', '[data-paywall]', '#login-wall', '.login-wall', '#cookie-wall', '.cookie-wall',
  '[data-testid="paywall"]', '[data-testid="cookie-wall"]', '#challenge-form',
].join(',')
const wallTitle = /^(?:log[ -]?in|sign[ -]?in|sign up|subscribe(?: to (?:read|continue))?|access denied|just a moment|attention required|verify (?:that )?you(?: are|'re) human|enable (?:javascript|cookies)|cookie consent|before you continue)\b/i
const wallCopy = /\b(?:(?:log[ -]?in|sign[ -]?in|subscribe) to (?:continue|keep) reading|(?:log[ -]?in|sign[ -]?in) to read (?:the full|this) article|(?:this (?:post|article) is|available) (?:only )?for (?:paid )?(?:members|subscribers) only|accept (?:all )?cookies to (?:continue|read|access)|(?:continue|read on) by (?:subscribing|signing in))\b/i

function articleBlocks(root: Element, base: string): ReaderBlock[] {
  const blocks: ReaderBlock[] = []
  const blockTag = /^(?:h[1-6]|p|blockquote|pre|ol|ul|hr|body|main|article|section|div|header|table|details|summary|dl|dd|dt)$/
  type Styling = Omit<ReaderRun, 'text'>
  function inline(node: Node, marks: Styling, runs: ReaderRun[], preserve = false): void {
    if (node.nodeType === 3) {
      const text = node.textContent ?? ''
      if (text) runs.push({ text: preserve ? text : text.replace(/\s+/gu, ' '), ...marks })
      return
    }
    if (node.nodeType !== 1) return
    const element = node as Element
    const tag = element.localName
    if (tag === 'ol' || tag === 'ul') return
    if (tag === 'br') {
      runs.push({ text: '\n', ...marks })
      return
    }
    if (tag === 'sup' && element.querySelector('a[href^="#"]') && /^\d+$/.test(readerText(element.textContent))) {
      runs.push({ text: `[${readerText(element.textContent)}]`, ...marks })
      return
    }
    const href = tag === 'a' ? readerHref(element.getAttribute('href'), base) : undefined
    const next = {
      ...marks, ...(/^(?:b|strong)$/.test(tag) ? { bold: true } : {}),
      ...(/^(?:i|em)$/.test(tag) ? { italic: true } : {}),
      ...(/^(?:code|kbd|samp)$/.test(tag) ? { code: true } : {}), ...(href ? { href } : {}),
    }
    const separate = /^(?:p|div|h[1-6])$/.test(tag)
    if (separate && runs.length) runs.push({ text: '\n', ...marks })
    for (const child of element.childNodes) inline(child, next, runs, preserve)
  }

  function emit(block: ReaderBlock): void {
    const { runs } = block
    if (block.type === 'divider') {
      if (blocks.length && blocks.at(-1)?.type !== 'divider') blocks.push(block)
      return
    }
    if (block.type !== 'code') {
      while (runs.length) {
        const first = runs[0]!
        first.text = first.text.trimStart()
        if (first.text) break
        runs.shift()
      }
      while (runs.length) {
        const last = runs.at(-1)!
        last.text = last.text.trimEnd()
        if (last.text) break
        runs.pop()
      }
    }
    if (runs.some((run) => run.text.trim())) blocks.push(block)
  }

  function visit(element: Element): void {
    const tag = element.localName
    const runs: ReaderRun[] = []
    if (/^(?:h[1-6]|p|blockquote|pre|summary|dd|dt)$/.test(tag)) {
      for (const child of element.childNodes) inline(child, {}, runs, tag === 'pre')
      if (tag.startsWith('h')) emit({ type: 'heading', level: Math.min(Number(tag[1]), 3) as 1 | 2 | 3, runs })
      else emit({ type: tag === 'blockquote' ? 'quote' : tag === 'pre' ? 'code' : 'paragraph', runs })
    } else if (tag === 'hr') {
      emit({ type: 'divider', runs })
    } else if (tag === 'ol' || tag === 'ul') {
      const ordered = tag === 'ol'
      const start = Number.parseInt(element.getAttribute('start') ?? '', 10)
      let index = Number.isSafeInteger(start) ? start : 1
      for (const li of element.children) {
        if (li.localName !== 'li') continue
        const listRuns: ReaderRun[] = []
        const value = Number.parseInt(li.getAttribute('value') ?? '', 10)
        if (Number.isSafeInteger(value)) index = value
        let first = true
        const flush = () => {
          if (!listRuns.some(({ text }) => text.trim())) return
          const runs = listRuns.splice(0)
          if (first) emit({ type: 'listItem', ordered, ...(ordered ? { index } : {}), runs })
          else emit({ type: 'paragraph', runs })
          first = false
        }
        for (const child of li.childNodes) {
          if (child.nodeType === 1 && /^(?:ol|ul)$/.test((child as Element).localName)) {
            flush()
            visit(child as Element)
          } else {
            inline(child, {}, listRuns)
          }
        }
        flush()
        index++
      }
    } else if (tag === 'table') {
      for (const row of element.querySelectorAll('tr')) {
        const cells: ReaderRun[] = []
        for (const cell of row.children) {
          if (cells.length) cells.push({ text: ' | ' })
          for (const child of cell.childNodes) inline(child, {}, cells)
        }
        emit({ type: 'paragraph', runs: cells })
      }
    } else {
      for (const child of element.childNodes) {
        if (child.nodeType === 1 && blockTag.test((child as Element).localName)) {
          emit({ type: 'paragraph', runs: runs.splice(0) })
          visit(child as Element)
        } else {
          inline(child, {}, runs)
        }
      }
      emit({ type: 'paragraph', runs })
    }
  }
  visit(root)
  if (blocks.at(-1)?.type === 'divider') blocks.pop()
  return blocks
}

export function parseLaterWeb(html: Buffer, url: URL): ReaderContent {
  const $ = loadBuffer(html)
  const { document } = parseHTML($.html())
  if (document.querySelectorAll('*').length > 30_000) return noReaderText
  const meta = (name: string) => readerText(document.querySelector(`meta[name="${name}"],meta[property="${name}"]`)?.getAttribute('content'))
  const title = meta('og:title') || readerText(document.title)
  const headline = readerText(document.querySelector('h1')?.textContent)
  const body = document.querySelector('body')
  if (!body) return noReaderText
  if (wallTitle.test(title) || wallTitle.test(headline) || document.querySelector(wall)
    || /\/(?:login|log-in|sign-in|signin|auth|consent)(?:\/|$)/i.test(url.pathname)) {
    return blockedReaderText
  }
  for (const node of document.querySelectorAll('script[type="application/ld+json"]')) {
    if (/"isAccessibleForFree"\s*:\s*(?:false|"false"|0)(?![\w.])/i.test(node.textContent ?? '')) return blockedReaderText
  }
  const site = meta('og:site_name')
  const copyright = Array.from(body.querySelectorAll('footer a'), (node) => readerText(node.textContent))
    .map((text) => /^©\s+([\p{L} .'-]+?)\s+\d{4}$/u.exec(text)?.[1]).find(Boolean)
  const author = meta('author') || meta('article:author') || copyright
    || /^(.*?)['’]s Blog$/i.exec(site)?.[1]
    || (url.hostname === 'darioamodei.com' && url.pathname.startsWith('/post/') ? 'Dario Amodei' : '')
  const published = meta('article:published_time')
  const headings = new Map(Array.from(body.querySelectorAll('h1,h2,h3,h4,h5,h6')).map((node) =>
    [readerText(node.textContent), Math.min(Number(node.localName[1]), 3) as 1 | 2 | 3]))
  const notes = Array.from(body.querySelectorAll('aside[aria-labelledby$="-footnotes-heading"] [id^="footnote-"]'))
  document.querySelectorAll(chrome).forEach((node) => node.remove())
  for (const header of body.querySelectorAll('section > header')) {
    const heading = header.querySelector('h2,h3,h4,h5,h6')
    if (heading) header.replaceWith(heading)
  }
  for (const node of body.querySelectorAll('em,strong,b,i')) {
    if (node.childNodes.length === 1 && node.firstChild?.nodeType === 3 && /^\s+$/u.test(node.textContent ?? '')) {
      node.replaceWith(document.createTextNode(node.textContent ?? ' '))
    }
  }
  if (Array.from(body.querySelectorAll('h1,h2,p')).some((node) => wallCopy.test(readerText(node.textContent)))) return blockedReaderText
  const factory = url.hostname === 'factory.com' && url.pathname.replace(/\/$/, '') === '/agent-readiness'
    ? factoryReadiness(document, url, headline) : null
  const extracted = new Defuddle(document, { url: url.href, removeImages: true, includeReplies: false, useAsync: false }).parse()
  const content = parseHTML(`<article>${extracted.content}</article>`).document
  const article = content.querySelector('article')
  if (!article) return noReaderText
  article.querySelectorAll(`${chrome},script,#footnotes li > p > sup:first-child`).forEach((node) => node.remove())
  const articleTitle = (factory ? headline : readerText(extracted.title) || title || headline || url.hostname).slice(0, 200)
  const blocks = factory ?? articleBlocks(article, url.href).flatMap((block): ReaderBlock[] => {
    const plain = readerText(block.runs.map(({ text }) => text).join(''))
    if (plain === articleTitle || plain === headline || /^the image for this (?:post|article) is by\b/i.test(plain)) return []
    const level = headings.get(plain)
    return [block.type === 'paragraph' && level ? { ...block, type: 'heading', level } : block]
  })
  if (blocks.length && notes.length) {
    blocks.push({ type: 'heading', level: 2, runs: [{ text: 'Notes' }] })
    for (const note of notes) {
      note.querySelectorAll(`${chrome},script`).forEach((node) => node.remove())
      blocks.push(...articleBlocks(note, url.href))
    }
  }
  return readyReaderText({
    title: articleTitle,
    author: readerText(extracted.author) || author || null,
    site: site || readerText(extracted.site) || url.hostname,
    publishedAt: readerDate(published || extracted.published),
    blocks,
  })
}

function factoryReadiness(document: Document, url: URL, headline: string): ReaderBlock[] | null {
  const intro = document.querySelector('main h1')?.closest('section')
  const reports = Array.from(document.querySelectorAll('main section')).find((node) =>
    /^See how popular open source projects score$/i.test(readerText(node.querySelector('h2')?.textContent)))
  if (!intro || !reports) return null
  const blocks = articleBlocks(intro, url.href).filter(({ runs }) => readerText(runs.map(({ text }) => text).join('')) !== headline)
  const heading = readerText(reports.querySelector('h2')?.textContent)
  const description = readerText(reports.querySelector('p')?.textContent)
  if (heading) blocks.push({ type: 'heading', level: 2, runs: [{ text: heading }] })
  if (description) blocks.push({ type: 'paragraph', runs: [{ text: description }] })
  for (const link of reports.querySelectorAll('a[href^="/agent-readiness/"]')) {
    const text = readerText(link.querySelector('h2')?.textContent)
    if (!text) continue
    const detail = Array.from(link.querySelectorAll('p'), (node) => readerText(node.textContent)).filter(Boolean).join(' · ')
    const href = readerHref(link.getAttribute('href'), url.href)
    blocks.push({ type: 'listItem', ordered: false, runs: [
      { text, ...(href ? { href } : {}) }, ...(detail ? [{ text: ` — ${detail}` }] : []),
    ] })
  }
  return blocks
}
