# Builds an invented Windows-format backup for tests. No real data.
import sqlite3,json,hashlib,zipfile,os,datetime,sys
SQL=open(os.path.join(os.path.dirname(os.path.abspath(__file__)),'..','base.sql')).read()
p='t.db'
if os.path.exists(p): os.remove(p)
c=sqlite3.connect(p)
for x in SQL.split(';\n--;\n'): c.execute(x)
def ins(t,**d):
    info=list(c.execute(f'PRAGMA table_info({t})')); cols=[r[1] for r in info]
    bad=[k for k in d if k not in cols]
    if bad: raise SystemExit(f'{t}: no column {bad}; has {cols}')
    for r in info:
        if r[3] and r[4] is None and r[1] not in d and not (r[5] and 'INT' in r[2].upper()): d[r[1]]=0 if ('INT' in r[2].upper() or 'REAL' in r[2].upper()) else ''
    c.execute(f"INSERT INTO {t}({','.join(d)}) VALUES({','.join('?'*len(d))})",list(d.values())); return c.execute('select last_insert_rowid()').fetchone()[0]
A=ins('Entities',Name='Alpha Test Trading',Code='AT',Currency='QAR',IsActive=1)
B=ins('Entities',Name='Beta Test Fitness',Code='BT',Currency='QAR',IsActive=1)
files={}
pdf=b'%PDF-1.4\n1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj\n2 0 obj<</Type/Pages/Kids[3 0 R]/Count 1>>endobj\n3 0 obj<</Type/Page/Parent 2 0 R/MediaBox[0 0 300 300]>>endobj\nxref\n0 4\n0000000000 65535 f \n0000000009 00000 n \n0000000052 00000 n \n0000000101 00000 n \ntrailer<</Size 4/Root 1 0 R>>\nstartxref\n165\n%%EOF'
files['Data/Payments/invoice one.pdf']=pdf; files['Data/HR/empty.txt']=b''; files['Data/Sales/copy.pdf']=pdf
files['Data/Sales/big.bin']=os.urandom(2_000_000)
for i in range(900):
    ins('PaymentVouchers',EntityId=A if i%2 else B,RecordId=f'PV{i}',VoucherNo=f'PV-AT-26{i:04d}',VoucherDate=f'{i%28+1:02d}-Nov-2026',Payee=f'Vendor {i%40}',Amount=100+i/100,Currency='QAR',Category='Rent',PaymentMode='Cash',Purpose="It's a “test” – عربي",LegacyJson='{"a":"'+'x'*1500+'"}')
ins('ReceiptVouchers',EntityId=A,RecordId='RV1',ReceiptNo='CRV-0001',ReceiptDate='2026-11-05',ReceivedFrom='Customer 1',Amount=500,Currency='QAR',ReceiptType='Cash')
ins('AppSettings',Key='Theme',Value='Emerald')
ins('AppSettings',Key='BigText',Value='z'*1_700_000)
C1=ins('PdcContracts',EntityId=A,Counterparty='Landlord Co')
ins('PdcCheques',EntityId=A,ContractId=C1,ChequeNo='000123',Bank='Test Bank',Counterparty='Landlord Co',DueDate='2027-01-05',AmountMinor=1250000,Currency='QAR',Direction='Issued',Status='Pending')
ins('PosManagementRecords',EntityId=A,Kind='Terminal',Id='t1',UniqueKey='TEST BANK|00012345',DataJson=json.dumps({'Id':'t1','EntityId':A,'Kind':'Terminal','Bank':'Test Bank','Tid':'00012345','Mid':'0009988','Status':'Active','LastActivity':'2026-12-01','InactivityLimit':60}),UpdatedUtc='2026-12-01')
c.commit(); c.close()
db=open(p,'rb').read(); files={'Data/AccountantsNext.db':db,**files}
m={'Product':'Accountants 6.0','BackupFormat':1,'CreatedAt':'2026-12-20T10:00:00','DatabaseEntry':'Data/AccountantsNext.db','Files':[{'Path':k,'Size':len(v),'Sha256':hashlib.sha256(v).hexdigest().upper()} for k,v in files.items()]}
def zipit(n,files,extra={}):
    with zipfile.ZipFile(n,'w',zipfile.ZIP_DEFLATED) as z:
        for k,v in files.items(): z.writestr(k,v)
        z.writestr('V6_BACKUP_MANIFEST.json',json.dumps(m)); 
        for k,v in extra.items(): z.writestr(k,v)
zipit('good.zip',files); zipit('bad.zip',{**files,'Data/Payments/invoice one.pdf':pdf[:-1]+b'X'}); zipit('incomplete.zip',files,{'INCOMPLETE_BACKUP.txt':'x'})
print('ok')
