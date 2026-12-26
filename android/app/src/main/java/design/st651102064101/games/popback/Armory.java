package design.st651102064101.games.popback;

import android.app.Dialog;
import android.content.Context;
import android.content.res.ColorStateList;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.RippleDrawable;
import android.os.Bundle;
import android.util.LruCache;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.view.Window;
import android.widget.BaseAdapter;
import android.widget.GridView;
import android.widget.HorizontalScrollView;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;
import androidx.core.view.ViewCompat;
import androidx.core.view.WindowCompat;
import androidx.core.view.WindowInsetsCompat;
import androidx.core.view.WindowInsetsControllerCompat;
import java.io.IOException;
import java.util.ArrayList;
import static android.view.ViewGroup.LayoutParams.MATCH_PARENT;
import static android.view.ViewGroup.LayoutParams.WRAP_CONTENT;

// The thumbnail, large preview, audio and playable item share one stable catalog ID.
final class Armory extends Dialog {
    private static final String[] GROUPS={"ทั้งหมด","ปืนพก","ปืนกลมือ","ไรเฟิล","ลูกซอง","สไนเปอร์","ปืนกลหนัก","เครื่องยิง","ระเบิด"};
    private static final int INK=0xff040e14, ICE=0xff59ffed, WHITE=Color.WHITE, DIM=0xffbfced3;
    private static final LruCache<Integer,Bitmap> plates=new LruCache<>(9*1024*1024) {
        @Override protected int sizeOf(Integer key,Bitmap image) { return image.getAllocationByteCount(); }
    };

    static Bitmap plate(Context context,Game.Weapon item,boolean detail) {
        int key=item.ordinal()*2+(detail?1:0);
        Bitmap image=plates.get(key);
        if (image!=null) return image;
        BitmapFactory.Options options=new BitmapFactory.Options();
        options.inSampleSize=detail?1:2;
        try (var stream=context.getAssets().open("Sidearm/Armory/"+item.ordinal()+".png")) {
            image=BitmapFactory.decodeStream(stream,null,options);
            if (image!=null) plates.put(key,image);
        } catch (IOException e) {
            android.util.Log.w("Armory","No preview for "+item.title,e);
        }
        return image;
    }

    private final MainActivity owner;
    private final boolean soundOn;
    private final ArrayList<Game.Weapon> choices=new ArrayList<>();
    private final Shelf adapter=new Shelf();
    private Game.Weapon selected;
    private float scale;
    private int tileHeight;
    private LinearLayout chips;
    private HorizontalScrollView scroller;
    private TextView count,title,group,capacity,capacityLabel,power,pace,paceLabel,equip;
    private GridView grid;
    private ImageView photo;
    private WeaponRange range;

    @Override protected void onStop() {
        owner.stopWeaponAudio();
        if (range!=null) range.dismiss();
        super.onStop();
    }

    Armory(MainActivity host,Game.Weapon current,boolean sound) {
        super(host,android.R.style.Theme_Material_NoActionBar_Fullscreen);
        owner=host;
        selected=current;
        soundOn=sound;
        setOwnerActivity(host);
    }

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        Window window=getWindow();
        if (window==null) return;
        WindowCompat.setDecorFitsSystemWindows(window,false);
        WindowInsetsControllerCompat bars=WindowCompat.getInsetsController(window,window.getDecorView());
        bars.setSystemBarsBehavior(WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);
        bars.hide(WindowInsetsCompat.Type.systemBars());
        var display=owner.getResources().getDisplayMetrics();
        int width=display.widthPixels,height=display.heightPixels;
        scale=Math.min(display.density*1.28f,Math.min(width/660f,height/374f));
        LinearLayout content=box(false);
        content.setBackground(new GradientDrawable(GradientDrawable.Orientation.TOP_BOTTOM,new int[]{0xff0c181f,INK}));
        content.setPadding(px(16),px(10),px(16),px(10));
        ViewCompat.setOnApplyWindowInsetsListener(content,(v,insets)->{
            var safe=insets.getInsets(WindowInsetsCompat.Type.displayCutout() | WindowInsetsCompat.Type.systemBars());
            v.setPadding(px(16)+safe.left,px(10)+safe.top,px(16)+safe.right,px(10)+safe.bottom);
            return insets;
        });
        setContentView(content);
        window.setLayout(MATCH_PARENT,MATCH_PARENT);
        setTitle("คลังอาวุธ");
        LinearLayout header=box(true);
        content.addView(header,params(MATCH_PARENT,px(44)));
        TextView close=text("×",29,WHITE);
        close.setContentDescription("ปิดคลังอาวุธ");
        button(close,0x1cffffff,40,v->dismiss());
        header.addView(close,params(px(42),px(42)));
        header.addView(text("คลังอาวุธ",24,WHITE),margin(WRAP_CONTENT,MATCH_PARENT,12,0));
        count=text("",17,ICE);
        count.setBackground(pill(0x2059ffed,18));
        header.addView(count,margin(px(45),px(31),10,0));
        header.addView(new View(owner),flex(true,1));
        TextView test=text("▶   ลองยิง",15,INK);
        test.setContentDescription("ลองยิง");
        button(test,ICE,22,v->{
            if (range!=null) return;
            owner.stopWeaponAudio();
            range=new WeaponRange(owner,selected);
            range.setOnDismissListener(dialog->range=null);
            range.show();
        });
        header.addView(test,params(px(108),px(40)));
        TextView preview=text(soundOn?"ıΙıΙı   ฟังเสียง":"ปิดเสียงอยู่",15,soundOn?ICE:DIM);
        preview.setContentDescription(soundOn?"ฟังเสียง":"ปิดเสียงอยู่");
        button(preview,0x15ffffff,22,v->owner.listen(selected));
        preview.setEnabled(soundOn);
        header.addView(preview,margin(px(121),px(40),8,0));

        LinearLayout body=box(true);
        var fill=flex(false,1);
        fill.topMargin=px(10);
        content.addView(body,fill);
        LinearLayout left=box(false), right=box(false);
        body.addView(left,flex(true,42));
        var slot=flex(true,58);
        slot.leftMargin=px(15);
        body.addView(right,slot);
        buildFeature(left);
        buildShelf(right);
        filter(0);
        grid.setSelection(choices.indexOf(selected));
    }

    private void buildFeature(LinearLayout left) {
        LinearLayout card=box(false);
        card.setPadding(px(13),px(10),px(13),px(12));
        GradientDrawable steel=new GradientDrawable(GradientDrawable.Orientation.TOP_BOTTOM,
                new int[]{0xff4a616b,0xff1d303b,0xff0f1d26});
        steel.setGradientType(GradientDrawable.RADIAL_GRADIENT);
        steel.setGradientCenter(.48f,.39f);
        steel.setGradientRadius(px(220));
        steel.setCornerRadius(px(19));
        steel.setStroke(px(1),0x24ffffff);
        card.setBackground(steel);
        card.addOnLayoutChangeListener((v,l,t,r,b,ol,ot,or,ob)->steel.setGradientRadius(.63f*Math.max(r-l,b-t)));
        left.addView(card,flex(false,1));
        LinearLayout headings=box(true);
        title=text("",30,WHITE);
        title.setGravity(Gravity.START|Gravity.CENTER_VERTICAL);
        title.setTypeface(Typeface.create("sans-serif-black",Typeface.NORMAL));
        title.setHorizontallyScrolling(false);
        title.setAutoSizeTextTypeUniformWithConfiguration(px(15),px(30),1,TypedValue.COMPLEX_UNIT_PX);
        headings.addView(title,flex(true,1));
        group=text("",15,ICE);
        headings.addView(group,margin(WRAP_CONTENT,MATCH_PARENT,12,0));
        card.addView(headings,params(MATCH_PARENT,px(38)));
        photo=new ImageView(owner);
        photo.setScaleType(ImageView.ScaleType.FIT_CENTER);
        card.addView(photo,flex(false,1));
        LinearLayout stats=box(true);
        stats.setBackground(pill(0x40000000,12));
        card.addView(stats,params(MATCH_PARENT,px(58)));
        capacity=text("",20,WHITE);
        capacityLabel=text("",13,DIM);
        power=text("",20,WHITE);
        pace=text("",20,WHITE);
        paceLabel=text("",13,DIM);
        stat(stats,capacity,capacityLabel);
        stat(stats,power,text("พลัง",13,DIM));
        stat(stats,pace,paceLabel);
        equip=text("✓   ใช้อาวุธนี้",18,INK);
        button(equip,ICE,15,v->{ owner.chooseWeapon(selected); dismiss(); });
        left.addView(equip,margin(MATCH_PARENT,px(49),0,10));
    }

    private void stat(LinearLayout stats,TextView value,TextView label) {
        if (stats.getChildCount()>0) {
            View line=new View(owner);
            line.setBackgroundColor(0x29ffffff);
            stats.addView(line,params(px(1),px(28)));
        }
        LinearLayout block=box(false);
        block.setGravity(Gravity.CENTER);
        block.addView(value,params(MATCH_PARENT,px(25)));
        block.addView(label,params(MATCH_PARENT,px(20)));
        stats.addView(block,flex(true,1));
    }

    private void buildShelf(LinearLayout right) {
        scroller=new HorizontalScrollView(owner);
        scroller.setHorizontalScrollBarEnabled(false);
        chips=box(true);
        scroller.addView(chips,new ViewGroup.LayoutParams(WRAP_CONTENT,MATCH_PARENT));
        right.addView(scroller,params(MATCH_PARENT,px(38)));
        for (int n=0;n<GROUPS.length;n++) {
            int j=n;
            TextView chip=text(GROUPS[n],15,WHITE);
            chip.setPadding(px(16),0,px(16),0);
            chip.setOnClickListener(v->filter(j));
            chips.addView(chip,margin(WRAP_CONTENT,px(36),n==0?0:7,0));
        }
        grid=new GridView(owner);
        grid.setVerticalSpacing(px(9));
        grid.setHorizontalSpacing(px(9));
        grid.setNumColumns(2);
        tileHeight=px(111);
        grid.setSelector(android.R.color.transparent);
        grid.setVerticalScrollBarEnabled(false);
        grid.setAdapter(adapter);
        grid.setOnItemClickListener((parent,v,pos,id)->select(choices.get(pos)));
        grid.addOnLayoutChangeListener((v,l,t,r,b,ol,ot,or,ob)->{
            int columns=r-l>=px(525)?3:2;
            int size=Math.max(px(83),Math.min(Math.min(px(161),(b-t-px(9))/2),
                    Math.round((r-l)*.65f/columns)));
            if (grid.getNumColumns()!=columns || size!=tileHeight) {
                grid.setNumColumns(columns);
                tileHeight=size;
                grid.post(adapter::notifyDataSetChanged);
            }
        });
        var rest=flex(false,1);
        rest.topMargin=px(8);
        right.addView(grid,rest);
    }

    private void filter(int index) {
        for (int i=0;i<chips.getChildCount();i++) {
            TextView button=(TextView)chips.getChildAt(i);
            button.setSelected(index==i);
            button.setTextColor(index==i?INK:WHITE);
            button.setBackground(pill(index==i?ICE:0x18ffffff,18));
        }
        View chip=chips.getChildAt(index);
        scroller.smoothScrollTo(chip.getLeft()-(scroller.getWidth()-chip.getWidth())/2,0);
        choices.clear();
        for (Game.Weapon w:Game.Weapon.values()) if(index==0 || w.group==index-1) choices.add(w);
        count.setText(Integer.toString(choices.size()));
        select(choices.contains(selected)?selected:choices.get(0));
        grid.setSelection(0);
    }

    private void select(Game.Weapon item) {
        boolean change=selected!=item;
        selected=item;
        title.setText(item.title);
        group.setText(GROUPS[item.group+1]);
        photo.setImageBitmap(plate(owner,item,true));
        if (change) owner.stopWeaponAudio();
        if (change && android.animation.ValueAnimator.areAnimatorsEnabled()) {
            photo.animate().cancel();
            photo.setAlpha(.35f);
            photo.setScaleX(.96f);
            photo.setScaleY(.96f);
            photo.animate().alpha(1).scaleX(1).scaleY(1).setDuration(150).start();
        }
        capacity.setText(Integer.toString(item.capacity));
        capacityLabel.setText(item.lob()?"จำนวน":"กระสุน");
        power.setText(Integer.toString(item.power));
        pace.setText(item.lob()?"ปา":Integer.toString(Math.round(60000f/item.intervalMS)));
        paceLabel.setText(item.lob()?"ทีละลูก":"นัด/นาที");
        equip.setContentDescription("ใช้อาวุธ "+item.title);
        adapter.notifyDataSetChanged();
    }

    private final class Shelf extends BaseAdapter {
        @Override public int getCount() { return choices.size(); }
        @Override public Game.Weapon getItem(int pos) { return choices.get(pos); }
        @Override public long getItemId(int pos) { return getItem(pos).ordinal(); }
        @Override public boolean hasStableIds() { return true; }
        @Override public View getView(int pos,View recycled,ViewGroup parent) {
            Tile tile=recycled instanceof Tile t?t:new Tile();
            tile.fill(getItem(pos));
            return tile;
        }
    }

    private final class Tile extends LinearLayout {
        private final ImageView image=new ImageView(owner);
        private final TextView name=text("",15,WHITE),rounds=text("",15,DIM);
        Tile() {
            super(owner);
            setOrientation(VERTICAL);
            setPadding(px(11),px(7),px(11),px(7));
            image.setScaleType(ImageView.ScaleType.FIT_CENTER);
            addView(image,flex(false,1));
            LinearLayout captions=box(true);
            name.setGravity(Gravity.CENTER_VERTICAL|Gravity.START);
            name.setHorizontallyScrolling(false);
            name.setAutoSizeTextTypeUniformWithConfiguration(px(10),px(15),1,TypedValue.COMPLEX_UNIT_PX);
            captions.addView(name,flex(true,1));
            captions.addView(rounds,params(WRAP_CONTENT,MATCH_PARENT));
            addView(captions,params(MATCH_PARENT,px(21)));
        }
        void fill(Game.Weapon item) {
            if (getLayoutParams()==null || getLayoutParams().height!=tileHeight)
                setLayoutParams(new android.widget.AbsListView.LayoutParams(MATCH_PARENT,tileHeight));
            boolean active=item==selected;
            GradientDrawable shape=pill(active?0x2059ffed:0x14ffffff,14);
            shape.setStroke(px(active?2:1),active?ICE:0x19ffffff);
            setBackground(shape);
            name.setText(item.title);
            image.setImageBitmap(plate(owner,item,false));
            rounds.setText(active?"✓":Integer.toString(item.capacity));
            rounds.setTextColor(active?ICE:DIM);
            setContentDescription(active?item.title+" เลือกอยู่":item.title);
        }
    }

    private int px(float amount) { return Math.round(amount*scale); }
    private LinearLayout box(boolean horizontal) {
        LinearLayout v=new LinearLayout(owner);
        v.setOrientation(horizontal?LinearLayout.HORIZONTAL:LinearLayout.VERTICAL);
        v.setGravity(Gravity.CENTER_VERTICAL);
        return v;
    }
    private LinearLayout.LayoutParams params(int w,int h) { return new LinearLayout.LayoutParams(w,h); }
    private LinearLayout.LayoutParams flex(boolean horizontal,float weight) {
        return new LinearLayout.LayoutParams(horizontal?0:MATCH_PARENT,horizontal?MATCH_PARENT:0,weight);
    }
    private LinearLayout.LayoutParams margin(int w,int h,int left,int top) {
        var lp=params(w,h);
        lp.setMargins(px(left),px(top),0,0);
        return lp;
    }
    private GradientDrawable pill(int color,int radius) {
        GradientDrawable d=new GradientDrawable();
        d.setCornerRadius(px(radius));
        d.setColor(color);
        return d;
    }
    private TextView text(String s,int size,int color) {
        TextView v=new TextView(owner);
        v.setGravity(Gravity.CENTER);
        v.setTextSize(TypedValue.COMPLEX_UNIT_PX,px(size));
        v.setTextColor(color);
        v.setText(s);
        v.setSingleLine(true);
        v.setIncludeFontPadding(false);
        v.setTypeface(Typeface.DEFAULT_BOLD);
        return v;
    }
    private void button(TextView v,int color,int radius,View.OnClickListener click) {
        v.setBackground(new RippleDrawable(ColorStateList.valueOf(0x338acaff),pill(color,radius),null));
        v.setFocusable(true);
        v.setOnClickListener(click);
    }
}
