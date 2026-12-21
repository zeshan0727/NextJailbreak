import openpyxl
def w(n,rows):
    b=openpyxl.Workbook(); s=b.active
    for r in rows: s.append(r)
    b.save(n)
w('pay.xlsx',[['Payroll'],['Emp NO','Employee','Entity','Position','Pay Basic (504103)','Pay HRA (504104)','Pay addition other (504119)','Pay deduction loan (102105)','Total Credit','Total Debit','Net payable (202301)'],['E1','Test Coach','Alpha Test Trading','Coach',5000,1500,200,300,6700,300,6400],['E2','Test Clerk','Alpha Test Trading','Clerk',3000,500,0,0,3500,0,3500]])
w('prov.xlsx',[['EMP NO','Employee','Entity','Leave balance','Leave salary (504108)','Airpassage (504109)','Gratuity (504111)'],['E1','Test Coach','Alpha Test Trading',10,500,100,300],['E2','Test Clerk','Alpha Test Trading',5,250,80,150]])
w('sales.xlsx',[['Sold items report'],['Item Name','Quantity','Sales','Category'],['Test value item',10,1000,'Food'],['Unknown item',2,200,'Food']])
w('tb.xlsx',[['Trial Balance'],['Alpha Test Trading'],['As at 30 November 2026'],['Account','Account Type','Debit - Year to date','Credit - Year to date'],['Sales (200)','Revenue','',1000],['Rent (400)','Expense',400,''],['Cost of goods (310)','Direct Costs',100,''],['Bank (090)','Bank',700,''],['Capital (900)','Equity','',200],['Total','',1200,1200]])
w('bank.xlsx',[['Statement of account'],['Date','Description','Debit','Credit','Balance'],['04/11/2026','TRF Vendor 39 129.99',129.99,None,1000],['05/11/2026','Customer 1 deposit',None,500,1500],['06/11/2026','BANK CHARGES',25,None,1475]])
