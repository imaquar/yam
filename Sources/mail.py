import sys, json, ssl, imaplib, smtplib, re, base64, email, socket, time
from email import policy
from email.message import EmailMessage
from email.utils import parseaddr, getaddresses, formatdate, make_msgid, parsedate_to_datetime
from html.parser import HTMLParser
from urllib.request import urlopen
from urllib.error import HTTPError
from urllib.parse import urlencode

socket.setdefaulttimeout(25)
tls = ssl.create_default_context()
tls.minimum_version = ssl.TLSVersion.TLSv1_2

def oauth(endpoint, **params):
    url = 'https://login.microsoftonline.com/common/oauth2/v2.0/' + endpoint
    try:
        with urlopen(url, urlencode(params).encode(), context=tls) as response:
            result = json.load(response)
    except HTTPError as error:
        result = json.load(error)
    if result.get('error') in ('authorization_pending', 'slow_down'):
        return {'pending': True, 'slow': result['error']=='slow_down'}
    if 'error' in result:
        raise ValueError(result.get('error_description',result['error'])[:280])
    return result

class Text(HTMLParser):
    def __init__(self):
        super().__init__()
        self.hidden = 0
        self.out = []
    def handle_starttag(self, tag, attrs):
        if tag in ('style','script','head'):
            self.hidden += 1
        if tag in ('p','br','div','li','tr','h1','h2','h3'):
            self.out.append('\n')
    def handle_endtag(self, tag):
        if tag in ('style','script','head'):
            self.hidden = max(0,self.hidden-1)
    def handle_data(self, data):
        if not self.hidden:
            self.out.append(data)

def read_message(raw, meta, full):
    m = email.message_from_bytes(raw, policy=policy.default)
    name, address = parseaddr(str(m.get('From','')))
    flags = imaplib.ParseFlags(meta)
    stamp = 0
    try:
        stamp = parsedate_to_datetime(str(m['Date'])).timestamp()
    except Exception:
        pass
    item = dict(id=int(re.search(rb'UID (\d+)',meta)[1]), sender=name or address or 'Без имени',
                address=address, reply=parseaddr(str(m.get('Reply-To','')))[1] or address,
                subject=str(m.get('Subject','')) or 'Без темы', date=stamp,
                unread=b'\\Seen' not in flags, starred=b'\\Flagged' in flags,
                mid=str(m.get('Message-ID','')), to=str(m.get('To','')), files=[])
    if full:
        part=m.get_body(preferencelist=('plain','html'))
        body=''
        if part:
            try:
                body=part.get_content()
            except (LookupError,UnicodeError):
                body=(part.get_payload(decode=True) or b'').decode('utf8','replace')
            if part.get_content_type()=='text/html':
                parser=Text()
                parser.feed(body)
                body=''.join(parser.out)
        item['body']=re.sub(r'\n[ \t\r\n]*\n','\n\n',body).strip()
        for p in m.walk():
            if not p.is_multipart() and (p.get_filename() or p.is_attachment()):
                data=p.get_payload(decode=True) or b''
                item['files'].append(dict(name=(p.get_filename() or 'file').split('/')[-1],data=base64.b64encode(data).decode()))
    return item

def checked(response):
    status, data = response
    if status!='OK':
        raise ValueError('Сервер отклонил команду. '+str(data[0])[:150])
    return data

def folders(lines):
    result=[dict(key='INBOX',name='Входящие',role='inbox')]
    for line in lines:
        if not isinstance(line,bytes):
            continue
        match=re.match(rb'\((.*?)\) (?:".*?"|NIL) (.*)',line)
        if not match:
            continue
        flags,key=match.groups()
        if b'\\noselect' in flags.lower():
            continue
        key=key.decode('ascii','replace')
        if key.startswith('"'):
            key=re.sub(r'\\(.)',r'\1',key[1:-1])
        if key.upper()=='INBOX':
            continue
        def decode(m):
            code=m[1].replace(',','/')
            return base64.b64decode(code+'===').decode('utf-16be','replace') if code else '&'
        name=re.sub(r'&([A-Za-z0-9+,]*)-',decode,key).split('/')[-1]
        role='folder'
        for kind,names in [('sent',['sent','sent messages','sent items','отправленные']),('drafts',['drafts','черновики']),('archive',['archive','архив']),('trash',['trash','deleted messages','deleted items','корзина','удаленные']),('junk',['spam','junk','спам']),('all',['all mail','вся почта'])]:
            if ('\\'+kind).encode() in flags.lower().split() or name.lower() in names:
                role=kind
                break
        result.append(dict(key=key,name=name,role=role))
    return result

def build(q,a):
    msg=EmailMessage(policy=policy.SMTP)
    recipients=[]
    for field in ('to','cc','bcc'):
        value=q.get(field,'').strip()
        if value:
            addresses=getaddresses([value])
            for _,addr in addresses:
                if not re.fullmatch(r'[^\s<>@,]+@[^\s<>@,]+',addr):
                    raise ValueError('Проверьте адрес получателя')
                recipients.append(addr)
            if field!='bcc':
                msg[field.title()]=value
    if not recipients or not q['to'].strip():
        raise ValueError('Укажите получателя')
    msg['From']=a['email']
    msg['Subject']=q['subject']
    msg['Date']=formatdate(localtime=True)
    msg['Message-ID']=make_msgid()
    if q.get('mid'):
        msg['In-Reply-To']=q['mid']
        msg['References']=q['mid']
    msg.set_content(q['body'],cte='base64')
    for f in q['files']:
        msg.add_attachment(base64.b64decode(f['data']),maintype='application',subtype='octet-stream',filename=f['name'])
    return msg.as_bytes(),recipients

def login_string(user,token):
    return 'user='+user+'\x01auth=Bearer '+token+'\x01\x01'

def connect(a,password):
    c=imaplib.IMAP4_SSL(a['imap'],int(a['ip']),ssl_context=tls,timeout=25)
    user=a['login'] or a['email']
    if a['client']:
        c.authenticate('XOAUTH2',lambda challenge: b'' if challenge else login_string(user,password).encode())
    else:
        c.login(user,password)
    return c

def send(q,a,password):
    raw,targets=build(q,a)
    port=int(a['sp'])
    if port==465:
        s=smtplib.SMTP_SSL(a['smtp'],port,context=tls)
    else:
        s=smtplib.SMTP(a['smtp'],port)
        s.starttls(context=tls)
    try:
        user=a['outLogin'] or a['email']
        if a['client']:
            s.auth('XOAUTH2',lambda challenge=None: '' if challenge else login_string(user,password))
        else:
            s.login(user,password)
        refused=s.sendmail(a['email'],targets,raw)
    finally:
        s.close()
    info='Отправлено'
    if refused:
        info+=' · Отказ для '+', '.join(refused)
    if q.get('dest'):
        try:
            with connect(a,password) as c:
                checked(c.append(c._quote(q['dest']),'(\\Seen)',imaplib.Time2Internaldate(time.time()),raw))
        except Exception:
            info+=' · Не удалось сохранить копию'
    return dict(info=info)

def literals(data):
    for i, entry in enumerate(data):
        if isinstance(entry, tuple):
            meta, raw = entry
            if i+1 < len(data) and isinstance(data[i+1], bytes):
                meta += b' ' + data[i+1]
            yield meta, raw

def run(q):
    a=q['account']
    op=q['op']
    secret=q['secret']
    if not re.fullmatch(r'[^\s<>@,]+@[^\s<>@,]+',a['email']):
        raise ValueError('Проверьте адрес отправителя')
    if any('\r' in v or '\n' in v for v in [secret,a.get('login',''),a.get('outLogin','')]):
        raise ValueError('Проверьте данные входа')
    if a['client']:
        client=a['client']
        if op=='device':
            return oauth('devicecode',client_id=client,scope='offline_access https://outlook.office.com/IMAP.AccessAsUser.All https://outlook.office.com/SMTP.Send')
        if op=='poll':
            return oauth('token',client_id=client,grant_type='urn:ietf:params:oauth:grant-type:device_code',device_code=secret)
        secret=oauth('token',client_id=client,grant_type='refresh_token',refresh_token=secret)['access_token']
    if op=='send':
        return send(q,a,secret)
    with connect(a,secret) as c:
        if op=='folders':
            return dict(folders=folders(checked(c.list())))
        count=int(checked(c.select(c._quote(q['box'])))[0])
        validity=c.response('UIDVALIDITY')[1][0]
        if validity is None:
            raise ValueError('Сервер не сообщил UIDVALIDITY')
        epoch=validity.decode()
        if op=='list':
            rows=[]
            if count:
                start=max(1,count-int(q['limit'])+1)
                data=checked(c.fetch(f'{start}:*','(UID FLAGS BODY.PEEK[HEADER.FIELDS (FROM TO DATE SUBJECT REPLY-TO MESSAGE-ID)])'))
                for meta, raw in literals(data):
                    rows.append(read_message(raw,meta,False))
            return dict(rows=sorted(rows,key=lambda x:x['id'],reverse=True),epoch=epoch,total=count)
        if epoch!=q['epoch']:
            raise ValueError('Папка изменилась. Обновите почту.')
        uid=str(int(q['uid']))
        if op=='read':
            data=checked(c.uid('fetch',uid,'(UID FLAGS BODY.PEEK[])'))
            for meta,raw in literals(data):
                if re.search(rb'UID (\d+)',meta)[1] == uid.encode():
                    row=read_message(meta=meta,raw=raw,full=True)
                    if row['unread']:
                        checked(c.uid('store',uid,'+FLAGS.SILENT','(\\Seen)'))
                        row['unread']=False
                    return dict(row=row)
            raise ValueError('Письмо больше недоступно')
        if op=='move':
            dest=c._quote(q['dest'])
            if 'MOVE' in c.capabilities:
                checked(c.uid('MOVE',uid,dest))
            elif 'UIDPLUS' in c.capabilities:
                checked(c.uid('COPY',uid,dest))
                checked(c.uid('STORE',uid,'+FLAGS.SILENT','(\\Deleted)'))
                checked(c.uid('EXPUNGE',uid))
            else:
                raise ValueError('Сервер не поддерживает безопасное перемещение')
        elif op in ('star','seen'):
            flag='(\\Flagged)' if op=='star' else '(\\Seen)'
            checked(c.uid('store',uid,('+' if q['on'] else '-')+'FLAGS.SILENT',flag))
        return {}

if __name__=='__main__':
    try:
        result=run(json.load(sys.stdin))
    except (imaplib.IMAP4.error,smtplib.SMTPAuthenticationError) as e:
        result=dict(error='Ошибка почтового сервера. Проверьте логин, пароль приложения и доступ к почте. '+str(e)[:160])
    except Exception as e:
        result=dict(error=str(e)[:300] or 'Сервер не ответил')
    print(json.dumps(result,ensure_ascii=True))
