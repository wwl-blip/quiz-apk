# -*- coding: utf-8 -*-
"""设计期回归验证：用本工作区 8 份真实考研政治题库文本检验解析规则准确率。
与 Dart 版 AnswerTableMatcher / QuestionSplitter 的核心规则保持一致。
"""
import json
import os
import re
import sys

SRC = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..', 'src'))
CN = '一二三四五六七八'

ANSWER_CELL = re.compile(r'^[A-H]{1,8}$')
NUM_CELL = re.compile(r'^\d{1,3}$')
VOLUME_HEADER = re.compile(r'(套卷|模拟试题|终极预测|冲刺卷|试卷)\s*[（(]\s*([一二三四五六七八九十\d]+)\s*[）)]')
QUESTION_HEADER = re.compile(r'^#*\s*(?:第\s*)?(\d{1,3})\s*(?:题\s*[.．、)）:：]?|[.．、)）:：])\s*(.*)$')
OPTION_LINE = re.compile(r'^#*\s*([A-H])\s*[.．、)）]\s*(.*)$')
PAREN_OPTION = re.compile(r'^#*\s*[（(]([A-H])[）)]\s*(.*)$')
ANSWER_LINE = re.compile(r'^#*\s*(?:【?参考答案】?|【?答案】?|答案)\s*[：:．.]?\s*(.*)$')
EXPL_LINE = re.compile(r'^#*\s*(?:【?解析】?|【?答案要点】|【?解析要点】|解析)\s*[：:]?\s*(.*)$')
INLINE_ANS = re.compile(r'(?<!\d)(\d{1,3})[.．、)）:：]\s*([A-H]{1,8})(?![A-Za-z])')


def clean(s):
    return re.sub(r'\s+', ' ', s.replace('\u00a0', ' ').replace('\u3000', ' ')).strip()


def is_noise(s):
    if s.startswith('#'):
        return False
    if not s:
        return True
    if re.match(r'^\d{1,4}$', s) or re.match(r'^第\s*\d+\s*页', s):
        return True
    if len(s) < 60 and '套卷' in s and ('考研政治' in s or '答案及解析' in s) \
            and not re.match(r'^\d+\s*[.．、)）]', s):
        return True
    return False


def to_lines(text):
    out = []
    section = ''
    for page, rawpage in enumerate(text.replace('\r\n', '\n').split('\n'), 1):
        s = clean(rawpage)
        if is_noise(s):
            continue
        out.append((s, page, section))
    return out


def split_by_volume(lines):
    marks = []
    last_vol = None
    for i, (text, _, _) in enumerate(lines):
        m = VOLUME_HEADER.search(text)
        if not m:
            continue
        if not (text.startswith('#') or '答案' in text or '试题' in text):
            continue
        vol = m.group(2)
        if vol == last_vol:
            continue
        last_vol = vol
        marks.append(i)
    if len(marks) < 2:
        return [('全卷', lines)]
    slices = []
    for i, start in enumerate(marks):
        end = marks[i + 1] if i + 1 < len(marks) else len(lines)
        key = VOLUME_HEADER.search(lines[start][0]).group(2)
        if end - start > 3:
            slices.append((key, lines[start:end]))
    return slices


def cells(line):
    return [x.strip() for x in line.split('|') if x.strip()]


def header_numbers(line):
    if '题号' not in line:
        return []
    parts = cells(line)
    if not parts or '题号' not in parts[0]:
        return []
    nums = []
    for p in parts[1:]:
        if not NUM_CELL.fullmatch(p):
            return []
        nums.append(int(p))
    return nums if len(nums) >= 2 else []


def row_answers(line):
    if '答案' not in line:
        return []
    parts = cells(line)
    if not parts or '答案' not in parts[0]:
        return []
    vals = []
    for p in parts[1:]:
        if not ANSWER_CELL.fullmatch(p):
            return []
        vals.append(p)
    return vals


def pairs_from_line(line):
    out = {}
    parts = cells(line) if '|' in line else [x for x in re.split(r'[\s,，]+', line) if x]
    i = 0
    while i + 1 < len(parts):
        lead = re.fullmatch(r'[（(]?(\d{1,3})[）).．、]?', parts[i])
        if lead:
            n = int(lead.group(1))
            ans = re.sub(r'^[.．、:：]', '', parts[i + 1])
            if 1 <= n <= 200 and ANSWER_CELL.fullmatch(ans):
                out[n] = ans
                i += 2
                continue
        i += 1
    for m in INLINE_ANS.finditer(line):
        n = int(m.group(1))
        if 1 <= n <= 200:
            out[n] = m.group(2)
    return out


def table_zone_range(lines):
    start = 0
    for i in range(min(40, len(lines))):
        t = lines[i][0]
        if re.search(r'(答案速查|参考答案速查|选择题答案|参考答案)', t) \
                and not re.match(r'^#*\s*\d+\s*[.．、)）]', t):
            start = i
            break
    end = start
    for i in range(start, min(start + 80, len(lines))):
        t = lines[i][0]
        if i > start:
            if re.match(r'^#*\s*\d{1,3}\s*[.．、)）]\s*[^|]', t) \
                    and not re.fullmatch(r'#*\s*\d{1,3}[.．、][A-H]{1,8}(\s+#*\d{1,3}[.．、][A-H]{1,8})*', t):
                break
        end = i + 1
    return start, end


def table_zone(lines):
    s, e = table_zone_range(lines)
    return lines[s:e]


def extract_answers(lines):
    zone = table_zone(lines)
    ans = {}
    for i in range(len(zone)):
        nums = header_numbers(zone[i][0])
        if nums:
            for k in range(i + 1, min(i + 4, len(zone))):
                vals = row_answers(zone[k][0])
                if vals:
                    for n, a in zip(nums, vals):
                        if 1 <= n <= 200:
                            ans[n] = a
                    break
    for item in zone:
        t = item[0]
        if '答案' in t and '|' not in t and not re.search(r'\d+\s*[.．、)）:：]\s*[A-H]', t):
            continue
        ans.update(pairs_from_line(t))
    return ans


def extract_answers_row_style(lines):
    """肖四/肖八速查表在原文中常为 |1|A|2|D| 行式；按全文行式补充。"""
    ans = {}
    for item in lines[:120]:
        t = item[0]
        if '|' in t and re.search(r'\|\s*\d{1,3}\s*\|', t):
            ans.update(pairs_from_line(t))
    return ans


def count_questions(lines):
    zs, ze = table_zone_range(lines)
    found = set()
    for idx, (t, _, _) in enumerate(lines):
        if zs <= idx < ze:
            continue
        m = QUESTION_HEADER.match(t)
        if m and 1 <= int(m.group(1)) <= 50:
            found.add(int(m.group(1)))
    return len(found)


def main():
    gold = json.load(open(os.path.join(SRC, 'answers.json'), encoding='utf-8'))
    files = [
        ('xiao4', 'xiao4_daan.txt'),
        ('xiao8', 'xiao8_daan.txt'),
        ('xutao', 'xt_daan.txt'),
    ]
    total_gold = 0
    total_match = 0
    total_q = 0
    for key, fn in files:
        text = open(os.path.join(SRC, fn), encoding='utf-8').read()
        slices = split_by_volume(to_lines(text))
        print(f'=== {fn} : {len(slices)} 卷 ===')
        for vol, lines in slices:
            expected = {int(k): v for k, v in gold[key].get(vol, {}).items()}
            extracted = extract_answers(lines)
            row = extract_answers_row_style(lines)
            # 行式表优先补充（肖四/肖八）
            if key != 'xutao':
                extracted = {**row, **extracted}
            match = sum(1 for n, a in expected.items() if extracted.get(n) == a)
            total_gold += len(expected)
            total_match += match
            qcount = count_questions(lines)
            total_q += qcount
            print(f'  卷{vol}: 速查表 {len(extracted)}/33 题, 与标准答案一致 {match}/{len(expected)}, 切题数 {qcount}')
    print(f'\n总计: 速查表准确率 {total_match}/{total_gold} = {total_match/total_gold:.1%}, 识别题数 {total_q}')


if __name__ == '__main__':
    main()
