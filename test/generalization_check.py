# -*- coding: utf-8 -*-
"""通用题库排版回归：与 Dart 版 QuestionSplitter 新规则等价，验证多种常见排版。"""
import re

QUESTION_HEADER = re.compile(r'^#*\s*(?:第\s*)?(\d{1,3})\s*(?:题\s*[.．、)）:：]?|[.．、)）:：])\s*(.*)$')
OPTION_LINE = re.compile(r'^#*\s*([A-H])\s*[.．、)）:：]\s*(.*)$')
SPACE_OPTION = re.compile(r'^#*\s*([A-H])\s+(.+)$')
PAREN_OPTION = re.compile(r'^#*\s*[（(]([A-H])[）)]\s*(.*)$')
ANSWER_LINE = re.compile(r'^#*\s*(?:【?\s*(?:正确|参考)?\s*答案\s*】?|答)\s*[：:．.、]?\s*(.*)$')
EXPL_LINE = re.compile(r'^#*\s*(?:【?\s*(?:试题\s*)?解析\s*】?|【?\s*答案要点\s*】?|【?解析要点】?|解析)\s*[：:]?\s*(.*)$')
INLINE_OPT = re.compile(r'(?:^|[\s（(])([A-H])\s*[.．、)）:：]\s*')
INLINE_ANS = re.compile(r'(?:【?\s*(?:正确|参考)?\s*答案\s*】?\s*[：:．.]?\s*)([A-H]{1,8}|正确|错误|对|错|√|×)')


def parse(lines):
    qs = []
    cur = None
    def flush():
        nonlocal cur
        if cur:
            qs.append(cur)
            cur = None
    for raw in lines:
        text = raw.strip()
        m = QUESTION_HEADER.match(text)
        if m and 1 <= int(m.group(1)) <= 200:
            flush()
            cur = {'no': int(m.group(1)), 'stem': '', 'options': {}, 'answer': '', 'expl': ''}
            rest = m.group(2).strip()
            if rest:
                prefix = split_inline(rest, cur)
                cur['stem'] += (prefix if prefix is not None else rest)
                capture_inline_ans(rest, cur)
            continue
        if not cur:
            continue
        phase = 'options' if cur['options'] else 'stem'
        if phase in ('stem', 'options'):
            prefix = split_inline(text, cur)
            if prefix is not None:
                if prefix:
                    cur['stem'] += ' ' + prefix
                capture_inline_ans(text, cur)
                continue
        om = OPTION_LINE.match(text) or PAREN_OPTION.match(text)
        if om:
            cur['options'][om.group(1)] = om.group(2).strip()
            capture_inline_ans(om.group(2), cur)
            continue
        if phase in ('stem', 'options'):
            som = SPACE_OPTION.match(text)
            if som and len(cur['options']) < 8:
                cur['options'][som.group(1)] = som.group(2).strip()
                capture_inline_ans(som.group(2), cur)
                continue
        am = ANSWER_LINE.match(text)
        if am and not EXPL_LINE.match(text) and not am.group(1).startswith(('速查', '表')):
            cur['answer'] = am.group(1).strip()
            continue
        em = EXPL_LINE.match(text)
        if em:
            cur['expl'] += ' ' + em.group(1).strip()
            continue
        capture_inline_ans(text, cur)
    flush()
    return qs


def split_inline(text, cur):
    marks = list(INLINE_OPT.finditer(text))
    if len(marks) < 2 or len({m.group(1) for m in marks}) < 2:
        return None
    prefix = text[:marks[0].start()].strip()
    for j, m in enumerate(marks):
        end = marks[j + 1].start() if j + 1 < len(marks) else len(text)
        cur['options'][m.group(1)] = text[m.end():end].strip()
    return prefix


def capture_inline_ans(text, cur):
    m = INLINE_ANS.search(text)
    if m:
        cur['answer'] = m.group(1)


CASES = [
    ('括号题号 + 独立选项 + 正确答案', [
        '1) 下列关于法人的说法，正确的是',
        'A. 法人必有法定代表人',
        'B. 法人以出资为限担责',
        'C. 法人可无财产',
        'D. 法人即自然人',
        '正确答案：A',
        '解析：A 项正确',
    ], 1, 'A', 4),
    ('第N题 + 选项同行 + 行内答案', [
        '第2题 下列选项正确的是 A. 甲 B. 乙 C. 丙 D. 丁 答案：B',
        '解析：乙正确',
    ], 1, 'B', 4),
    ('圆括号选项 + 答：', [
        '3. 判断： peaceful rise 是',
        '（A）正确',
        '（B）错误',
        '答：A',
    ], 1, 'A', 2),
    ('空格分隔选项 + 三位数题号', [
        '101. 五选项题示例',
        'A 甲',
        'B 乙',
        'C 丙',
        'D 丁',
        'E 戊',
        '【参考答案】ACE',
    ], 1, 'ACE', 5),
    ('判断题 + 多选', [
        '1、判断：该说法正确',
        '答案：正确',
        '2、以下正确的有',
        'A. 一 B. 二 C. 三 D. 四',
        '答案：ABD',
    ], 2, 'ABD', 4),
]

for name, lines, want_n, want_ans, want_opts in CASES:
    qs = parse(lines)
    ok = len(qs) == want_n and qs[-1]['answer'] == want_ans and len(qs[-1]['options']) == want_opts
    print(('PASS' if ok else 'FAIL'), name, '->',
          f"题数={len(qs)} 末题答案={qs[-1]['answer'] if qs else None} 选项数={len(qs[-1]['options']) if qs else 0}")
    if not ok:
        print('   ', qs)
