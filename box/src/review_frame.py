"""A transient view for automatic recovery. Raw pixels are opt-in by control,
not by application. Never store images, AX values, OCR strings or model prose."""
import base64
import io
import re

from form_fields import PRIVATE

# Public toolbar labels used to bound the image, never to choose an action.
SEARCH = re.compile(r"[QO0〇○🔍⌕]?(?:搜[索尋寻]|查找|尋找|search|find)[.…。]*", re.I)
CONTROL = re.compile(r"菜单|選單|工具|视图|檢視|筛选|篩選|排序|返回|前进|上一页|下一页|更多|"
                     r"menu|tools|view|filter|sort|back|next|more|settings|options|help", re.I)
SECRET = re.compile(PRIVATE.pattern+r"|passkey|api[ _-]?key|密钥|金鑰|助记词|私钥|安全码|验证码|授權碼", re.I)
TEXT = re.compile(r"[\w\u4e00-\u9fff]{2,}")
GREY = (128,128,128)


def encode(im):
    buf = io.BytesIO()
    im.save(buf, "JPEG", quality=91)
    return buf.getvalue()


def surface(helper):
    state = helper.now() or {}
    win = state.get("win")
    if not state.get("front") or state.get("locked") or not win or len(win)!=4:
        return None
    x,y,r,b = map(int,win)
    rect = max(0,x),max(0,y),min(1920,r),min(1080,b)
    if rect[2]-rect[0]<60 or rect[3]-rect[1]<40: return None
    return state["front"], rect


def symbols(pic, rect, rows):
    """Find small flat graphic components on a custom-drawn surface with
    no control metadata. Return only quantised silhouettes, never the photo.
    Group equal-colour samples, discard text, textured regions and large areas."""
    from PIL import Image
    x0,y0,x1,y1 = rect
    scale = 5
    w,h = (x1-x0)//scale,(y1-y0)//scale
    tile = pic.image().crop((x0,y0,x0+w*scale,y0+h*scale)).resize((w,h),4)
    for _,x,y,a,b in rows:
        i,j = (x-x0)//scale,(y-y0)//scale
        tile.paste(GREY,(i-1,j-1,i+a//scale+2,j+b//scale+2))
    # A flat colour can be a glyph. One or two pixels of a photo cannot.
    colours = tile.point([min(255,round(i/32)*32) for i in range(256)]*3)
    pixels = list(colours.getdata())
    seen = bytearray(w*h)
    result = Image.new("RGB",(w,h),GREY)
    mask = Image.new("L",(w,h),0)
    count = 0
    for idx,rgb in enumerate(pixels):
        if seen[idx] or max(rgb)-min(rgb)<48: continue
        cells = [idx]
        seen[idx] = 1
        for k in cells:
            for n in (k-w,k+w,k-1,k+1):
                if (0<=n<len(pixels) and not seen[n] and pixels[n]==rgb
                        and abs(n%w-k%w)<=1):
                    cells.append(n)
                    seen[n]=1
        if not 14<=len(cells)<=420: continue
        left,right = min(k%w for k in cells),max(k%w for k in cells)
        top,bottom = min(cells)//w,max(cells)//w
        a,b = 1+right-left,1+bottom-top
        if min(a,b)<5 or max(a,b)>28 or len(cells)<.27*a*b: continue
        count += 1
        if count>32: return None
        for k in cells: result.putpixel((k%w,k//w),rgb)
        mask.paste(255,(left,top,right+1,bottom+1))
    if not count: return None
    size = (w*scale,h*scale)
    return result.resize(size,0),mask.resize(size,0)


class View:
    """Silhouette of the active layout, plus small visible toolbar controls.
    Unlike a manual screenshot this cannot reveal the desktop or chat body."""
    def __init__(self, state, pic, rows, items, private, layout_only, covers=()):
        from PIL import Image, ImageDraw
        self.state, self.pic = state, pic
        x0,y0,x1,y1 = state[1]
        self.mask = Image.new("L",(1920,1080),0)
        self.regions = []
        def include(x,y,r,b):
            rect = (max(x0,x),max(y0,y),min(x1,r),min(y1,b))
            if rect[0]>=rect[2] or rect[1]>=rect[3]: return
            self.mask.paste(255,rect)
            self.regions.append(rect)

        # The diagram shows relative positions, not downsampled private content.
        shape = Image.new("RGB",(x1-x0,y1-y0),(230,230,230))
        draw = ImageDraw.Draw(shape)
        for label,x,y,w,h in rows:
            if w<=0 or h<=0: continue
            i,j = x-x0,y-y0
            draw.rectangle((i,j,i+w,j+h),fill=(180,180,180))
            if layout_only or j<0 or j+h>64 or h>36 or w>125: continue
            label = "".join(label.split())
            if SEARCH.fullmatch(label):
                # Only the empty search widget and immediate neighbours.
                include(x-36,y-10,x+w+116,y+h+10)
            elif not private and CONTROL.fullmatch(label):
                include(x-36,y-8,x+w+36,y+h+8)
        for e in items:
            if e.get("off") or e.get("role") not in ("button","menubutton","tab","menuitem"): continue
            x,y,w,h = (int(e[k]) for k in ("x","y","w","h"))
            if not (0<w<=180 and 0<h<=64): continue
            draw.rectangle((x-x0,y-y0,x-x0+w,y-y0+h),outline=(90,90,90),width=2)
            if not private and not layout_only and not e.get("value"):
                include(x,y,x+w,y+h)

        for label,x,y,w,h in rows:
            label = "".join(label.split())
            if SEARCH.fullmatch(label) or CONTROL.fullmatch(label): continue
            if TEXT.search(label) or any(c.isdigit() for c in label):
                self.mask.paste(0,(x-3,y-3,x+w+3,y+h+3))
        self.image = Image.new("RGB",(1920,1080),GREY)
        if self.regions: self.image.paste(pic.image(),mask=self.mask)
        if not layout_only and not private and not self.regions:
            graphics = symbols(pic,state[1],rows)
            if graphics:
                image,mask = graphics
                self.image.paste(image,(x0,y0))
                self.mask.paste(mask,(x0,y0))
                self.regions.append(state[1])
        for box in covers:
            self.mask.paste(0,box)
            self.image.paste(GREY,box)
        if not self.mask.getbbox(): self.regions.clear()
        shape.paste(self.image.crop(state[1]),mask=self.mask.crop(state[1]))
        shape.thumbnail((960,540))
        self.diagram = encode(shape)

    def controls(self):
        """Inspect the actual visible controls before choosing the method.
        Small widgets can disappear entirely in a window-sized thumbnail."""
        from PIL import Image
        bounds = self.mask.getbbox()
        if not bounds: return self.diagram
        patch = self.image.crop(bounds)
        w,h = patch.size
        scale = min(4.,1120/w,630/h)
        patch = patch.resize((max(1,round(scale*w)),max(1,round(scale*h))),3)
        canvas = Image.new("RGB",(patch.width+32,patch.height+32),GREY)
        canvas.paste(patch,(16,16))
        return encode(canvas)

    def position(self, s, target):
        """The usual visual locator needs a 1920x1080 canvas. Its checks
        cannot target a masked pixel, a different surface or a stale control."""
        from PIL import Image
        # Keep the locator's coordinate system. Enlarge the union of visible
        # regions, with padding. Never resample pixels from the raw frame.
        bounds = self.mask.getbbox()
        if not bounds: return None
        left,top,right,bottom = bounds
        width,height = right-left,bottom-top
        factor = max(1,min(4,1760//width,940//height))
        dx,dy = (1920-factor*width)//2,(1080-factor*height)//2
        canvas = Image.new("RGB",(1920,1080),GREY)
        canvas.paste(self.image.crop(bounds).resize((factor*width,factor*height),3),(dx,dy))
        r = s.find(target,base64.b64encode(encode(canvas)).decode(),18)
        s.ready()
        if not isinstance(r,dict) or r.get("sure") is not True or r.get("risky") is not False:
            return None
        x,y = r.get("x"),r.get("y")
        if type(x) is not int or type(y) is not int or not (0<=x<1920 and 0<=y<1080):
            return None
        x,y = left+(x-dx)//factor,top+(y-dy)//factor
        if not (left<=x<right and top<=y<bottom): return None
        if not self.mask.getpixel((x,y)) or self.state!=surface(s.helper): return None
        now = s.look()
        s.ready()
        if self.state!=surface(s.helper) or self.pic.diff(now,(x-20,y-20,x+20,y+20),32,step=1)>.04:
            return None
        return x,y
