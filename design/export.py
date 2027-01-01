"""Build the Windows icon and comparison sheet from the Flutter artwork."""
from pathlib import Path
from PIL import Image, ImageDraw

root = Path(__file__).parent
icon = Image.open(root / 'bookmark.png').convert('RGBA')
sizes = [16, 20, 24, 32, 40, 48, 64, 96, 128, 256]
icon.save(root.parent / 'windows/runner/resources/app_icon.ico',
          sizes=[(n,n) for n in sizes])
sheet = Image.new('RGB', (1080, 620), '#151619')
draw = ImageDraw.Draw(sheet)
draw.rectangle((0,310,1080,620), fill='#faf6f0')

def place(image,x,y,width):
    scaled = image.resize((width,round(width*image.height/image.width)), Image.Resampling.LANCZOS)
    sheet.paste(scaled,(x,y),scaled)

for i, name in enumerate(['lettering', 'lettering-light']):
    y = 310*i
    place(icon, 64, y+48, 214)
    place(Image.open(root / (name+'.png')).convert('RGBA'), 345, y+47, 675)
    for pos, n in [(348,48),(428,32),(491,24),(545,16)]:
        place(icon,pos,y+230-n//2,n)
sheet.save(root/'scorate.png')
