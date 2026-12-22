import unittest
from unittest.mock import patch, MagicMock
import sys
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'Sources'))
import mail

meta = rb'2 (UID 42 FLAGS (\Seen \Flagged) BODY[] {10}'
account = dict(email='me@example.org',client='',sp='587',smtp='smtp.example.org',outLogin='')
request = dict(account=account,op='send',secret='test',to='a@example.com',cc='b@example.org',
               bcc='c@example.org',subject='Тема',body='Привет!',files=[dict(name='файл.txt',data='YWJj')])

class MailTests(unittest.TestCase):
    def test_roundtrip(self):
        raw,recipients=mail.build(request,account)
        self.assertEqual(recipients,['a@example.com','b@example.org','c@example.org'])
        self.assertNotIn(b'c@example.org',raw)
        row=mail.read_message(raw,meta,True)
        self.assertEqual(row['subject'],'Тема')
        self.assertEqual(row['files'],request['files'])
        self.assertEqual(row['body'],'Привет!')
        self.assertTrue(row['starred'])
        self.assertFalse(row['unread'])
        self.assertEqual(row['id'],42)

    def test_smtp(self):
        with patch.object(mail.smtplib,'SMTP') as smtp:
            smtp.return_value.sendmail.return_value={}
            self.assertEqual(mail.run(request)['info'],'Отправлено')
            self.assertEqual([x[0] for x in smtp.return_value.method_calls],['starttls','login','sendmail','close'])

    def test_bad_address(self):
        with self.assertRaises(ValueError):
            mail.build(dict(request,to='bad'),account)

    def test_html(self):
        raw=b'Content-Type: text/html\r\n\r\n<head>title</head><p>Hi<img src="https://example.org"></p><script>hidden</script>'
        self.assertEqual(mail.read_message(raw,meta,True)['body'],'Hi')

    def test_folders(self):
        out=mail.folders([rb'(\Noselect) "/" "[Gmail]"',rb'(\Sent) "/" "[Gmail]/Sent Mail"',rb'() "/" "&BBAEQARFBDgEMg-"'])
        self.assertEqual([f['role'] for f in out],['inbox','sent','archive'])

    def test_imap(self):
        with patch.object(mail,'connect') as connect:
            server=connect.return_value.__enter__.return_value
            server.select.return_value=('OK',[b'300'])
            server.response.return_value=('UIDVALIDITY',[b'7'])
            server.fetch.return_value=('OK',[(meta,b'Subject: Hello\r\n\r\n'),b')'])
            q=dict(request,op='list',box='INBOX',limit=60)
            self.assertEqual(mail.run(q)['rows'][0]['subject'],'Hello')
            self.assertEqual(server.fetch.call_args.args[0],'241:*')
            with self.assertRaises(ValueError):
                mail.run(dict(q,op='move',uid=42,epoch='6',dest='Trash'))
            server.uid.assert_not_called()
            server.uid.return_value=('OK',[b''])
            server.capabilities=('MOVE',)
            mail.run(dict(q,op='move',uid=42,epoch='7',dest='Trash'))
            server.uid.assert_called_once_with('MOVE','42',server._quote.return_value)
