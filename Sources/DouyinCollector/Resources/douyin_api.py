#!/usr/bin/env python3
"""
douyin_api.py — 抖音 Web API 桥接脚本 v3
=========================================
供 DouyinCollector Swift app 调用。

a_bogus 签名: 通过 Node.js 子进程调用 bdms 方案（mafqla/douyin-api）
  - lib/runtime/sign_cli.js 入口
  - lib/runtime/bdms/ 补环境 + 混淆 JS 签名

用法:
  python3 douyin_api.py post_list <sec_user_id> [--cookie-file PATH] [--max-cursor N] [--count N]
  python3 douyin_api.py video_detail <aweme_id> [--cookie-file PATH]
"""

import sys
import json
import subprocess
import urllib.request
import urllib.parse
import socket
import time
import random
import os
import argparse
from typing import Optional
from pathlib import Path
from urllib.parse import quote

# 全局 socket 超时（防止 DNS/TCP 连接无限阻塞）
socket.setdefaulttimeout(15)


# ============================================================================
# Section 1: a_bogus 签名 — Node.js bdms 方案 (mafqla/douyin-api)
# ============================================================================

# sign_cli.js 路径解析：先看脚本同目录的 douyin_sign/（打包后或本地完整 checkout），
# 找不到再回退到 ~/.leif/douyin-collector/douyin_sign/（敏感 bundle 的存放点）
_LEIF_SIGN_DIR = Path(os.path.expanduser("~/.leif/douyin-collector/douyin_sign"))


def _resolve_sign_cli() -> Path:
    candidates = [
        Path(__file__).parent / "douyin_sign" / "sign_cli.js",
        _LEIF_SIGN_DIR / "sign_cli.js",
    ]
    for c in candidates:
        if c.is_file():
            return c
    raise RuntimeError(
        "未找到 sign_cli.js。期望位置:\n"
        f"  - {candidates[0]}\n"
        f"  - {candidates[1]}\n"
        "请从 ~/.leif/douyin-collector/douyin_sign/ 恢复 douyin_sign/ 到脚本同目录,"
        "或在 ~/.leif/douyin-collector/douyin_sign/ 下放好签名 bundle。"
    )


_SIGN_CLI_PATH: Optional[Path] = None  # lazily resolved
_NODE_BIN = None  # lazily detected


def _sign_cli_path() -> Path:
    global _SIGN_CLI_PATH
    if _SIGN_CLI_PATH is None:
        _SIGN_CLI_PATH = _resolve_sign_cli()
    return _SIGN_CLI_PATH


def _find_node() -> str:
    """查找 node 可执行文件路径"""
    global _NODE_BIN
    if _NODE_BIN:
        return _NODE_BIN
    candidates = [
        "/opt/homebrew/bin/node",
        "/usr/local/bin/node",
        "/usr/bin/node",
    ]
    for c in candidates:
        if os.path.isfile(c) and os.access(c, os.X_OK):
            _NODE_BIN = c
            return c
    # 尝试 which
    try:
        result = subprocess.run(["which", "node"], capture_output=True, text=True, timeout=5)
        if result.returncode == 0:
            path = result.stdout.strip()
            if os.path.isfile(path):
                _NODE_BIN = path
                return path
    except Exception:
        pass
    raise RuntimeError(
        "未找到 Node.js。请安装: brew install node"
    )


def generate_abogus(full_url: str, uifid: str = "", method: str = "GET", body: str = "") -> str:
    """
    通过 Node.js 子进程生成 a_bogus（bdms 方案）。
    参考: mafqla/douyin-api utils/request.py get_sign_bdms()

    Args:
        full_url: 完整的请求 URL（含域名和 query string）
        uifid: 浏览器 UIFID cookie 值（可选）
        method: GET 或 POST
        body: POST 请求体（application/x-www-form-urlencoded 格式）

    Returns:
        a_bogus 签名字符串
    """
    node = _find_node()
    payload = json.dumps({
        "url": full_url,
        "uifid": uifid,
        "method": (method or "GET").upper(),
        "body": body or "",
    })

    try:
        sign_cli = _sign_cli_path()
        print(f"[sign] calling Node.js ({sign_cli})...", file=sys.stderr)
        # 用 Popen + communicate 代替 subprocess.run(timeout=)
        # —— Popen.communicate(timeout=) 在子线程读 pipe + 写 stdin,
        #    死锁时能强制打破;而 subprocess.run 的 timeout 在子进程自身
        #    卡死(bdms JSVMP 死循环)时不生效 —— Python 整个卡在 wait
        proc = subprocess.Popen(
            [node, str(sign_cli)],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,  # 抑制 bdms.js 的大量调试输出
            text=True,
            cwd=str(sign_cli.parent),
        )
        try:
            stdout, _ = proc.communicate(input=payload, timeout=30)
        except subprocess.TimeoutExpired:
            # Node 卡死:强 kill 并抛错
            proc.kill()
            try:
                proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                proc.terminate()
            raise RuntimeError("Node.js 签名超时(30s),已强制 kill — 签名可能失效,需重试")

        marker = "__SIGN_RESULT__"
        for line in stdout.splitlines():
            idx = line.find(marker)
            if idx != -1:
                data = json.loads(line[idx + len(marker):])
                a_bogus = data.get("a_bogus", "")
                if a_bogus:
                    return a_bogus
                raise RuntimeError(f"Node.js 签名失败: {data.get('error', '')}")
        raise RuntimeError(
            f"Node.js 签名无结果\n"
            f"stdout: {stdout[-500:]}"
        )
    except json.JSONDecodeError as e:
        raise RuntimeError(f"Node.js 输出解析失败: {e}")


def _fallback_abogus() -> str:
    """纯 Python 时间戳查表法兜底（映射表可能过期）"""
    # s4 编码表
    s4 = "Dkdpgh2ZmsQB80/MfvV36XI1R45-WUAlEixNLwoqYTOPuzKFjJnry79HbGcaStCe"
    keystream = [
        124, 32, 32, 103, 57, 169, 137, 173, 34, 160, 126, 208, 194, 157, 195, 125,
        31, 142, 154, 52, 20, 251, 65, 114, 19, 177, 213, 42, 143, 112, 91, 249,
        231, 37, 224, 220, 18, 35, 226, 105, 112, 102, 45, 172, 251, 198, 249, 157,
        100, 183, 80, 3, 157, 160, 32, 170, 44, 246, 244, 239, 125, 194, 156, 128,
        80, 219, 86, 112, 243, 248, 150, 88, 215, 36, 3, 89, 225, 214, 228, 121,
        110, 7, 21, 202, 227, 19, 163, 34, 202, 69, 186, 84, 145, 215, 173, 181,
        197, 100, 109, 227, 214, 42, 50, 175, 38, 12, 181, 72, 7, 199, 232, 219,
        83, 26, 150, 51, 159, 72, 228, 56, 90, 72, 159, 91, 100, 96, 134, 74,
        248, 82, 136, 207
    ]
    ts = int(time.time() * 1000)
    # 用固定 bb（从映射表最近邻）
    bb = bytearray([119, 36, 0, 55, 176, 173, 43, 252, 162, 238, 63, 217, 119, 157, 60, 73, 14, 204, 31, 52, 8, 178, 98, 48, 9, 243, 246, 43, 9, 236, 87, 122, 210, 200, 213, 174, 46, 219, 198, 107, 124, 103, 179, 132, 223, 192, 225, 7, 244, 245, 170, 3, 79, 160, 12, 186, 51, 244, 101, 95, 109, 195, 156, 128, 192, 242, 164, 84, 214, 150, 154, 200, 66, 38, 26, 121, 201, 166, 220, 74, 146, 62, 1, 250, 82, 109, 150, 82, 98, 55, 162, 103, 108, 230, 185, 133, 224, 22, 49, 223, 246, 17, 0, 158, 23, 50, 160, 56, 182, 241, 220, 235, 191, 43, 139, 11, 60, 120, 144, 4, 123, 56, 143, 98, 197, 94, 213, 30, 16, 126, 187, 172, 190, 66, 173, 94, 235, 53, 119, 184])
    encrypted = bytearray(len(bb))
    for i in range(len(bb)):
        encrypted[i] = bb[i] ^ keystream[i % len(keystream)]
    prefix = bytearray([random.randint(0, 255) for _ in range(4)])
    final = prefix + encrypted
    result = []
    i = 0; n = len(final)
    while i < n:
        if i + 2 < n:
            b1, b2, b3 = final[i], final[i+1], final[i+2]
            result.append(s4[(b1 >> 2) & 0x3f])
            result.append(s4[((b1 << 4) | (b2 >> 4)) & 0x3f])
            result.append(s4[((b2 << 2) | (b3 >> 6)) & 0x3f])
            result.append(s4[b3 & 0x3f]); i += 3
        elif i + 1 < n:
            b1, b2 = final[i], final[i+1]
            result.append(s4[(b1 >> 2) & 0x3f])
            result.append(s4[((b1 << 4) | (b2 >> 4)) & 0x3f])
            result.append(s4[(b2 << 2) & 0x3f]); i += 2
        else:
            b1 = final[i]
            result.append(s4[(b1 >> 2) & 0x3f])
            result.append(s4[(b1 << 4) & 0x3f]); i += 1
    return ''.join(result)


# ============================================================================
# Section 2: Cookie 解析
# ============================================================================

def parse_netscape_cookies(filepath: str) -> dict:
    """解析 Netscape 格式 cookie 文件，返回 {name: value} 字典。"""
    cookies = {}
    if not os.path.exists(filepath):
        return cookies
    with open(filepath, 'r') as f:
        for line in f:
            line = line.strip()
            if not line or line.startswith('#'):
                continue
            parts = line.split('\t')
            if len(parts) >= 7:
                domain = parts[0]
                name = parts[5]
                value = parts[6]
                if 'douyin.com' in domain or 'douyinec.com' in domain:
                    cookies[name] = value
    return cookies


def cookies_to_header(cookies: dict) -> str:
    return '; '.join(f'{k}={v}' for k, v in cookies.items())


# ============================================================================
# Section 3: 抖音 API 调用
# ============================================================================

DOUYIN_HOST = 'https://www.douyin.com'
DEFAULT_UA = (
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) "
    "AppleWebKit/537.36 (KHTML, like Gecko) "
    "Chrome/126.0.0.0 Safari/537.36"
)

BASE_PARAMS = {
    'device_platform': 'webapp',
    'aid': '6383',
    'channel': 'channel_pc_web',
    'update_version_code': '170400',
    'pc_client_type': '1',
    'version_code': '190500',
    'version_name': '19.5.0',
    'cookie_enabled': 'true',
    'screen_width': '2560',  # 来自 cookie dy_swidth，默认 2560
    'screen_height': '1440',  # 来自 cookie dy_sheight，默认 1440
    'browser_language': 'zh-CN',
    'browser_platform': 'Win32',  # 与 mafqla/douyin-api 一致
    'browser_name': 'Chrome',
    'browser_version': '126.0.0.0',  # 与 mafqla/douyin-api 一致
    'browser_online': 'true',
    'engine_name': 'Blink',
    'engine_version': '126.0.0.0',  # 与 browser_version 一致
    'os_name': 'Windows',  # 与 mafqla/douyin-api 一致
    'os_version': '10',
    'cpu_core_num': '24',
    'device_memory': '8',
    'platform': 'PC',
    'downlink': '10',
    'effective_type': '4g',
    'round_trip_time': '50',
}

HEADERS_TEMPLATE = {
    "User-Agent": DEFAULT_UA,
    "sec-fetch-site": "same-origin",
    "sec-fetch-mode": "cors",
    "sec-fetch-dest": "empty",
    "sec-ch-ua-platform": "macOS",
    "sec-ch-ua-mobile": "?0",
    "sec-ch-ua": '"Chromium";v="131", "Not A(Brand";v="24", "Google Chrome";v="131"',
    "referer": "https://www.douyin.com/",
    "accept-language": "zh-CN,zh;q=0.9,en;q=0.8",
    "accept": "application/json, text/plain, */*",
}


def build_params(extra: dict, cookies: dict) -> dict:
    """构建完整请求参数（合并 base + extra + cookie 相关字段）"""
    params = dict(BASE_PARAMS)
    params.update(extra)

    # 从 cookie 提取设备信息
    if 'dy_swidth' in cookies:
        params['screen_width'] = cookies['dy_swidth']
    if 'dy_sheight' in cookies:
        params['screen_height'] = cookies['dy_sheight']
    if 'device_web_cpu_core' in cookies:
        params['cpu_core_num'] = cookies['device_web_cpu_core']
    if 'device_web_memory_size' in cookies:
        params['device_memory'] = cookies['device_web_memory_size']
    if 's_v_web_id' in cookies:
        params['verifyFp'] = cookies['s_v_web_id']
        params['fp'] = cookies['s_v_web_id']
    if 'UIFID' in cookies:
        params['uifid'] = cookies['UIFID']
    if 'msToken' in cookies:
        params['msToken'] = cookies['msToken']
    else:
        # 生成随机 msToken
        base_str = 'ABCDEFGHIGKLMNOPQRSTUVWXYZabcdefghigklmnopqrstuvwxyz0123456789='
        params['msToken'] = ''.join(random.choice(base_str) for _ in range(120))

    return params


def make_request(uri: str, params: dict, cookies: dict,
                 cookie_file: Optional[str] = None) -> dict:
    """
    调用抖音 Web API。

    Args:
        uri: API 路径，如 '/aweme/v1/web/aweme/post/'
        params: 额外参数字典（会被合并到 base params）
        cookies: cookie 字典
        cookie_file: cookie 文件路径（若 cookies 为空则从此读取）

    Returns:
        API 响应的 JSON dict
    """
    if not cookies and cookie_file:
        cookies = parse_netscape_cookies(cookie_file)

    full_params = build_params(params, cookies)

    # 先构建不含 a_bogus 的 URL（签名输入需要）
    url = f'{DOUYIN_HOST}{uri}'
    query_before_sign = '&'.join([f'{k}={quote(str(v))}' for k, v in full_params.items()])
    full_url_before_sign = f'{url}?{query_before_sign}'

    # 通过 Node.js bdms 生成 a_bogus
    uifid = cookies.get('UIFID', '')
    try:
        a_bogus = generate_abogus(full_url_before_sign, uifid=uifid)
    except RuntimeError as e:
        print(f"WARNING: a_bogus generation failed: {e}", file=sys.stderr)
        print("Trying time-lookup fallback...", file=sys.stderr)
        a_bogus = _fallback_abogus()

    full_params['a_bogus'] = a_bogus
    query = '&'.join([f'{k}={quote(str(v))}' for k, v in full_params.items()])
    full_url = f'{url}?{query}'

    # 构建 headers
    headers = dict(HEADERS_TEMPLATE)
    headers['referer'] = _referer_for(uri, params)

    if cookies:
        headers['Cookie'] = cookies_to_header(cookies)

    req = urllib.request.Request(full_url, headers=headers)

    try:
        with urllib.request.urlopen(req, timeout=20) as resp:
            body = resp.read().decode('utf-8')
            if not body:
                raise RuntimeError(f"API returned empty body (HTTP {resp.status})")
            return json.loads(body)
    except urllib.error.HTTPError as e:
        body = e.read().decode('utf-8', errors='replace')
        raise RuntimeError(f"HTTP {e.code}: {body[:500]}")
    except urllib.error.URLError as e:
        raise RuntimeError(f"Network error: {e.reason}")


def _referer_for(uri: str, params: dict) -> str:
    """根据 API 路径返回合适的 Referer"""
    mapping = {
        '/aweme/v1/web/aweme/post/': f"https://www.douyin.com/user/{params.get('sec_user_id', '')}?",
        '/aweme/v1/web/user/profile/other/': f"https://www.douyin.com/user/{params.get('sec_user_id', '')}?",
        '/aweme/v1/web/aweme/detail/': f"https://www.douyin.com/video/{params.get('aweme_id', '')}",
        '/aweme/v1/web/comment/list/': f"https://www.douyin.com/video/{params.get('aweme_id', '')}",
    }
    return mapping.get(uri, 'https://www.douyin.com/?recommend=1')


def fetch_posts_page(
    sec_user_id: str,
    max_cursor: int = 0,
    count: int = 18,
    cookie_file: Optional[str] = None,
) -> dict:
    """获取博主一页视频列表"""
    cookies = parse_netscape_cookies(cookie_file) if cookie_file else {}
    return make_request('/aweme/v1/web/aweme/post/', {
        'sec_user_id': sec_user_id,
        'max_cursor': str(max_cursor),
        'count': str(count),
        'locate_query': 'false',
        'show_live_replay_strategy': '1',
        'need_time_list': '0',
        'time_list_query': '0',
        'whale_cut_token': '',
        'cut_version': '1',
        'host_abi': 'x64',
        'page_source_from': 'user_profile',
    }, cookies)


def fetch_all_posts(
    sec_user_id: str,
    cookie_file: Optional[str] = None,
    max_pages: int = 50,
    on_page: callable = None,
) -> list:
    """分页获取博主全部视频列表"""
    all_posts = []
    cursor = 0

    for page in range(max_pages):
        print(f"[page {page+1}] cursor={cursor}", file=sys.stderr)
        resp = fetch_posts_page(
            sec_user_id=sec_user_id,
            max_cursor=cursor,
            count=18,
            cookie_file=cookie_file,
        )

        if resp.get('status_code') != 0:
            msg = resp.get('status_msg', 'Unknown error')
            raise RuntimeError(f"API error (status_code={resp.get('status_code')}): {msg}")

        aweme_list = resp.get('aweme_list', [])
        all_posts.extend(aweme_list)

        total = resp.get('total_number', resp.get('extra', {}).get('total', 0))
        if on_page:
            on_page(len(all_posts), total)

        has_more = resp.get('has_more', 0)
        if not has_more:
            break

        cursor = resp.get('max_cursor', 0)
        if cursor == 0:
            break

        time.sleep(0.3)

    return all_posts


def fetch_video_detail(
    aweme_id: str,
    cookie_file: Optional[str] = None,
) -> dict:
    """获取单个视频详情"""
    cookies = parse_netscape_cookies(cookie_file) if cookie_file else {}
    return make_request('/aweme/v1/web/aweme/detail/', {
        'aweme_id': aweme_id,
    }, cookies)


# ============================================================================
# Section 4: 命令行接口
# ============================================================================

DEFAULT_COOKIE_FILE = os.path.expanduser(
    "~/Library/Application Support/DouyinCollector/cookies.txt"
)


def cmd_post_list(args):
    """post_list 子命令：获取博主视频列表"""
    cookie_file = args.cookie_file or DEFAULT_COOKIE_FILE

    if args.all:
        def progress(done, total):
            print(f"PROGRESS:{done}:{total}", file=sys.stderr)

        posts = fetch_all_posts(
            sec_user_id=args.sec_user_id,
            cookie_file=cookie_file,
            max_pages=args.max_pages,
            on_page=progress,
        )
        output = {"status": "ok", "aweme_list": posts, "total": len(posts)}
    else:
        resp = fetch_posts_page(
            sec_user_id=args.sec_user_id,
            max_cursor=args.max_cursor,
            count=args.count,
            cookie_file=cookie_file,
        )
        output = resp

    json.dump(output, sys.stdout, ensure_ascii=False, indent=2)


def cmd_video_detail(args):
    """video_detail 子命令：获取单个视频详情"""
    cookie_file = args.cookie_file or DEFAULT_COOKIE_FILE
    resp = fetch_video_detail(
        aweme_id=args.aweme_id,
        cookie_file=cookie_file,
    )
    json.dump(resp, sys.stdout, ensure_ascii=False, indent=2)


def main():
    parser = argparse.ArgumentParser(description="Douyin Web API bridge v2")
    subparsers = parser.add_subparsers(dest='command', help='Commands')

    # post_list
    p = subparsers.add_parser('post_list', help='Fetch user post list')
    p.add_argument('sec_user_id')
    p.add_argument('--cookie-file')
    p.add_argument('--max-cursor', type=int, default=0)
    p.add_argument('--count', type=int, default=18)
    p.add_argument('--all', action='store_true')
    p.add_argument('--max-pages', type=int, default=50)
    p.set_defaults(func=cmd_post_list)

    # video_detail
    v = subparsers.add_parser('video_detail', help='Fetch single video detail')
    v.add_argument('aweme_id')
    v.add_argument('--cookie-file')
    v.set_defaults(func=cmd_video_detail)

    args = parser.parse_args()
    if not args.command:
        parser.print_help()
        sys.exit(1)

    try:
        args.func(args)
    except Exception as e:
        print(f"ERROR: {e}", file=sys.stderr)
        sys.exit(1)


if __name__ == '__main__':
    main()
