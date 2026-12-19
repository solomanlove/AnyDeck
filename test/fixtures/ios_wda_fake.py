#!/usr/bin/env python3
"""本地假 CLI：验证真实子进程、HTTP 和清理，不访问设备。"""
import json
import os
import signal
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from socketserver import TCPServer

args = sys.argv[1:]
with open(Path(__file__).with_suffix('.calls'), 'a') as calls:
    calls.write(json.dumps({'pid': os.getpid(), 'args': args}) + '\n')
if args[0] == 'apps':
    print(json.dumps([{'CFBundleIdentifier': 'com.anydeck.WebDriverAgentRunner.xctrunner',
                       'CFBundleName': 'WDA'}]))
elif args[0] in ('image', 'info'):
    print('{}')
elif args[0] == 'runwda':
    if Path(__file__).with_suffix('.denied').exists():
        sys.exit('Request to launch WDA failed (com.apple.dt.deviceprocesscontrolservice)')
    if Path(__file__).with_suffix('.runner-fails').exists():
        sys.exit('cannot start test runner: broken pipe')
    phone = next(a.split('=', 1)[1] for a in args if a.startswith('--udid='))
    Path(__file__).with_suffix('.ready-' + phone).touch()
    signal.pause()
else:
    assert args[:3] == ['--source', '127.0.0.1', '--local']
    assert args[3] == '--udid'
    phone = args[4]
    port = int(args[5].split(':')[0])

    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *_):
            pass

        def do_GET(self):
            self.respond()

        def do_POST(self):
            self.respond()

        def respond(self):
            body = self.rfile.read(int(self.headers.get('Content-Length', 0)))
            with open(Path(__file__).with_suffix('.payloads'), 'a') as payloads:
                payloads.write(json.dumps({'path': self.path,
                                           'body': json.loads(body) if body else None}) + '\n')
            with open(Path(__file__).with_suffix('.requests'), 'a') as requests:
                requests.write(self.path + '\n')
            # 测试可模拟丢失单次响应、持续无响应或 Session 失效。
            fault_file = Path(__file__).with_suffix('.fault')
            fault = json.loads(fault_file.read_text()) if fault_file.exists() else {}
            applies = fault.get('path') in ('*', self.path)
            if applies and fault.get('kind') == 'timeout':
                time.sleep(fault.get('delaySeconds', 0.8))
            if applies and fault.get('kind') == 'invalidSession':
                value = {'error': 'invalid session id', 'message': 'Session expired'}
            elif self.path == '/session':
                value = {'sessionId': phone}
            elif self.path == '/status':
                value = {'ready': Path(__file__).with_suffix('.ready-' + phone).exists()}
            elif self.path.endswith('/window/size'):
                value = {'width': 375, 'height': 667}
            elif self.path.endswith('/orientation'):
                value = 'PORTRAIT'
            else:
                value = None
            data = json.dumps({'value': value}).encode()
            self.send_response(200)
            self.send_header('Content-Length', str(len(data)))
            self.end_headers()
            try:
                self.wfile.write(data)
            except (BrokenPipeError, ConnectionResetError):
                pass

    class LoopbackHTTPServer(ThreadingHTTPServer):
        def server_bind(self):
            # HTTPServer 默认在监听前反查主机名，macOS Runner 的回环反查可能阻塞。
            TCPServer.server_bind(self)
            self.server_name, self.server_port = self.server_address

    LoopbackHTTPServer(('127.0.0.1', port), Handler).serve_forever()
