import sys
from PIL import Image
D='E:/meta quest pro 眼動遊戲設計/build/shots/'
n=sys.argv[1:]
c=2 if len(n)>1 else 1
r=(len(n)+c-1)//c
im=Image.new('RGB',(c*960,r*540))
for i,k in enumerate(n): im.paste(Image.open(D+k+'.png').convert('RGB').resize((960,540)),((i%c)*960,(i//c)*540))
im.save('sheet.png')
