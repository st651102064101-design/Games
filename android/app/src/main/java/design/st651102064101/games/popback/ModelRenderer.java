package design.st651102064101.games.popback;

import android.content.res.AssetManager;
import static android.opengl.GLES20.*;
import android.opengl.Matrix;
import android.opengl.GLUtils;
import android.graphics.BitmapFactory;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.util.zip.GZIPInputStream;

// Indexed meshes from android/tools/Mesh.swift. Each vertex belongs to one
// animated part. The recoil and reload curves use the same keys as the iOS rig.
final class ModelRenderer {
    private static final String VERTEX="""
        attribute vec3 position, normal, color;
        attribute float part, finish;
        attribute vec2 uv;
        uniform mat4 projection, model, joint;
        uniform vec4 pose, action;
        uniform vec3 moving;
        uniform float segments[14];
        uniform float aimed;
        uniform vec3 led;
        uniform mediump int kind;
        varying mediump vec3 N,V,C,L;
        varying highp vec2 texCoord;
        varying mediump float surface;
        void main() {
            vec3 p=position/16000.0;
            vec3 n=normal;
            L=p;
            texCoord=uv;
            surface=finish;
            if (kind==0) {
                if (part==1.0 || part==34.0 || (part>=6.0 && part<20.0)) p.z+=0.088*pose.x;
                if (part==2.0) {
                    p=(joint*vec4(p,1.0)).xyz;
                    n=mat3(joint)*n;
                }
                if (part==3.0) p+=moving*pose.y;
                if (part==36.0 || part==39.0) {
                    float a=part==36.0 ? pose.w : action.x;
                    vec2 c=part==36.0 ? vec2(0.) : vec2(0.,action.y);
                    mat2 rot=mat2(cos(a),sin(a),-sin(a),cos(a));
                    p.xy=rot*(p.xy-c)+c;
                    n.xy=rot*n.xy;
                    if(part==39.0) p.x-=.144*pose.y;
                }
                if (part==37.0) p.z+=action.z;
                if (part==38.0) {
                    mat2 rot=mat2(cos(action.w),sin(action.w),-sin(action.w),cos(action.w));
                    p.yz=rot*(p.yz-vec2(-.06,-.26))+vec2(-.06,-.26);
                    n.yz=rot*n.yz;
                }
                if (part==4.0) p+=vec3(-0.005,-0.006,0.054)*pose.x;
            } else if (kind==1) {
                if (part==1.0) {
                    p=(joint*vec4(p,1.0)).xyz;
                    n=mat3(joint)*n;
                }
                if (part==2.0) {
                    vec2 hub=sign(p.xz)*vec2(0.183,0.105);
                    float t=pose.w*sign(hub.x*hub.y);
                    mat2 r=mat2(cos(t),sin(t),-sin(t),cos(t));
                    p.xz=hub+r*(p.xz-hub);
                    n.xz=r*n.xz;
                }
            }
            vec4 eye=model*vec4(p,1.0);
            gl_Position=projection*eye;
            if (kind==0 && part==5.0 && pose.z>0.5) gl_Position=vec4(0.,0.,2.,1.);
            N=normalize(mat3(model)*n);
            V=-eye.xyz;
            C=color;
            if (kind==0 && part>=34.0 && part<36.0 && aimed<0.94) gl_Position=vec4(0.,0.,2.,1.);
            if (kind==0 && part>=6.0 && part<34.0) {
                int i=int(part)-(part<20.0 ? 6 : 20);
                if (segments[i]<0.5) gl_Position=vec4(0.,0.,2.,1.);
                C=led;
            }
        }
        """;
    private static final String FRAGMENT="""
        precision mediump float;
        uniform sampler2D fieldKit;
        varying mediump vec3 N,V,C,L;
        varying highp vec2 texCoord;
        varying mediump float surface;
        uniform mediump int kind;
        void main() {
            vec3 n=normalize(N), v=normalize(V);
            vec3 l=normalize(vec3(-0.52,0.82,0.32));
            vec3 rim=normalize(vec3(0.63,0.37,-0.75));
            vec2 grain=(L.xy+vec2(0.63,0.32)*L.z)*375.0;
            float pebbles=fract(52.982*fract(dot(floor(grain),vec2(0.06711,0.005836))));
            float weave=sin(grain.x+grain.y)*sin(grain.x-grain.y);
            float metal=surface>=4.5 ? (surface<5.5 ? .92:.1) : (kind==0 && L.y<-.095 ? 0.0:.95);
            float gloss=pow(max(0.0,dot(n,normalize(l+v))),mix(14.0,54.0,metal));
            float edge=pow(1.0-clamp(dot(n,v),0.0,1.0),3.0);
            vec3 light=vec3(0.44)+vec3(1.0,0.93,0.82)*max(0.0,dot(n,l))
                    +vec3(0.46,0.57,0.71)*max(0.0,dot(n,rim));
            float textureTone=mix(0.91+0.25*pebbles+0.14*weave,0.96+0.13*pebbles,metal);
            vec3 base=C*light*textureTone+vec3(0.064+0.26*metal)*gloss+vec3(0.12,0.14,0.16)*edge;
            if (surface>0.5 && surface<2.5) {
                vec3 albedo=texture2D(fieldKit,texCoord).rgb;
                float highlight=surface>1.5 ? 0.19 : 0.035;
                base=albedo*(vec3(0.83)+light*0.20)+gloss*highlight+edge*0.022;
            }
            if (surface>4.5) {
                float patina=sin(dot(L,vec3(51.,174.,28.))+weave*.6);
                float wood=sin(L.y*482.+2.7*sin(L.z*13.+L.x*19.)+sin(L.y*44.));
                float grainTone=surface>6.5 ? .16*wood : .046*patina;
                float worn=step(.968,pebbles)*metal*.14;
                base=C*light*(.915+.145*pebbles+grainTone)
                    +(.059+.235*metal)*gloss+edge*vec3(.06,.07,.08)+worn*edge;
            }
            if (surface>2.5 && surface<3.5) base=C;
            if (kind==2) base=vec3(1.0,0.65,0.14)+0.58*abs(dot(n,v));
            if (kind==3) base=vec3(0.17,0.19,0.12)*light+0.13*gloss;
            gl_FragColor=surface>3.5 && surface<4.5 ? vec4(0.011,0.012,0.014,0.16):vec4(base,1.0);
        }
        """;
    private final AssetManager assets;
    private final float[] projection=new float[16],model=new float[16],joint=new float[16],inverse=new float[16];
    private final float[] from=new float[4], origin=new float[4];
    private final int uProjection,uModel,uJoint,uPose,uKind,uSegments,uLed,uAimed,uAction,uMoving;
    private static final int[] MASK={0x3f,0x06,0x5b,0x4f,0x66,0x6d,0x7d,0x07,0x7f,0x6f};
    private final float[] segments=new float[14];
    private int displayed=-1;

    private void counter(int ammo,Game.Weapon weapon) {
        int band=weapon.ammoBand(ammo), key=100*band+ammo;
        if (key==displayed) return;
        displayed=key;
        int value=Math.max(0,Math.min(99,ammo));
        int mask=MASK[value/10] | (MASK[value%10]<<7);
        for (int i=0;i<14;i++) segments[i]=(mask>>i)&1;
        glUniform1fv(uSegments,14,segments,0);
        switch(band) {
            case 0 -> glUniform3f(uLed,1,.19f,.16f);
            case 1 -> glUniform3f(uLed,1,.52f,.08f);
            case 2 -> glUniform3f(uLed,1,.89f,.19f);
            default -> glUniform3f(uLed,.28f,1,.57f);
        }
    }
    private final java.util.Map<String,Mesh> grips=new java.util.HashMap<>();
    private Mesh body;
    private Game.Weapon equipped;
    private Mesh drone,bullet,panel;
    private Sidearm pistol;
    private final int program;

    static int shader(int type,String source) {
        int id=glCreateShader(type);
        glShaderSource(id,source);
        glCompileShader(id);
        int[] ok=new int[1];
        glGetShaderiv(id,GL_COMPILE_STATUS,ok,0);
        if (ok[0]==0) throw new IllegalStateException(glGetShaderInfoLog(id));
        return id;
    }

    ModelRenderer(AssetManager assets) {
        this.assets=assets;
        program=glCreateProgram();
        glAttachShader(program,shader(GL_VERTEX_SHADER,VERTEX));
        glAttachShader(program,shader(GL_FRAGMENT_SHADER,FRAGMENT));
        String[] inputs={"position","normal","color","part","finish","uv"};
        for (int i=0;i<inputs.length;i++) glBindAttribLocation(program,i,inputs[i]);
        glLinkProgram(program);
        int[] ok=new int[1];
        glGetProgramiv(program,GL_LINK_STATUS,ok,0);
        if (ok[0]==0) throw new IllegalStateException(glGetProgramInfoLog(program));
        glUseProgram(program);
        for (int i=0;i<inputs.length;i++) glEnableVertexAttribArray(i);
        uProjection=glGetUniformLocation(program,"projection");
        uModel=glGetUniformLocation(program,"model");
        uJoint=glGetUniformLocation(program,"joint");
        uPose=glGetUniformLocation(program,"pose");
        uKind=glGetUniformLocation(program,"kind");
        uSegments=glGetUniformLocation(program,"segments[0]");
        uLed=glGetUniformLocation(program,"led");
        uAimed=glGetUniformLocation(program,"aimed");
        uMoving=glGetUniformLocation(program,"moving");
        uAction=glGetUniformLocation(program,"action");
        // The image is NPOT. GLES 2 requires clamp + non-mipmapped filtering.
        try (var stream=assets.open("FieldKit.png")) {
            var kit=BitmapFactory.decodeStream(stream);
            if (kit==null) throw new IllegalStateException("Missing field kit texture");
            int[] handles=new int[1];
            glGenTextures(1,handles,0);
            glActiveTexture(GL_TEXTURE0);
            glBindTexture(GL_TEXTURE_2D,handles[0]);
            glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_WRAP_S,GL_CLAMP_TO_EDGE);
            glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_WRAP_T,GL_CLAMP_TO_EDGE);
            glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_MIN_FILTER,GL_LINEAR);
            glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_MAG_FILTER,GL_LINEAR);
            GLUtils.texImage2D(GL_TEXTURE_2D,0,kit,0);
            kit.recycle();
            glUniform1i(glGetUniformLocation(program,"fieldKit"),0);
        } catch (IOException e) { throw new IllegalStateException("Field kit",e); }
        glEnable(GL_DEPTH_TEST);
        glEnable(GL_BLEND);
        glBlendFunc(GL_ONE,GL_ONE_MINUS_SRC_ALPHA);
        glClearColor(0,0,0,0);
    }

    private static final int STRIDE=18;
    private record Batch(int vertices,int indices,int count) {}
    private final class Mesh {
        private final Batch[] batches;
        Mesh(String name) {
            try (java.io.InputStream stream=name.endsWith(".pbw") ? assets.open(name)
                    : new GZIPInputStream(assets.open(name+".mesh"))) {
                ByteArrayOutputStream data=new ByteArrayOutputStream();
                byte[] bytes=new byte[32768];
                int n;
                while ((n=stream.read(bytes))!=-1) data.write(bytes,0,n);
                ByteBuffer input=ByteBuffer.allocateDirect(data.size()).order(ByteOrder.LITTLE_ENDIAN);
                input.put(data.toByteArray()).rewind();
                batches=new Batch[input.getInt()];
                for (int i=0;i<batches.length;i++) {
                    int vertices=input.getInt(), count=input.getInt();
                    int[] buffers=new int[2];
                    glGenBuffers(2,buffers,0);
                    glBindBuffer(GL_ARRAY_BUFFER,buffers[0]);
                    glBufferData(GL_ARRAY_BUFFER,vertices*STRIDE,input,GL_STATIC_DRAW);
                    input.position(input.position()+vertices*STRIDE);
                    glBindBuffer(GL_ELEMENT_ARRAY_BUFFER,buffers[1]);
                    glBufferData(GL_ELEMENT_ARRAY_BUFFER,count*2,input,GL_STATIC_DRAW);
                    input.position(input.position()+count*2);
                    batches[i]=new Batch(buffers[0],buffers[1],count);
                }
            } catch (IOException e) { throw new IllegalStateException(name,e); }
        }
        void release() {
            for (var b:batches) glDeleteBuffers(2,new int[]{b.vertices,b.indices},0);
        }

        void draw(int kind) {
            glUniform1i(uKind,kind);
            glUniformMatrix4fv(uModel,1,false,model,0);
            glUniformMatrix4fv(uJoint,1,false,joint,0);
            for (Batch b:batches) {
                glBindBuffer(GL_ARRAY_BUFFER,b.vertices);
                glBindBuffer(GL_ELEMENT_ARRAY_BUFFER,b.indices);
                glVertexAttribPointer(0,3,GL_SHORT,false,STRIDE,0);
                glVertexAttribPointer(1,3,GL_BYTE,true,STRIDE,6);
                glVertexAttribPointer(2,3,GL_UNSIGNED_BYTE,true,STRIDE,9);
                glVertexAttribPointer(3,1,GL_UNSIGNED_BYTE,false,STRIDE,12);
                glVertexAttribPointer(4,1,GL_UNSIGNED_BYTE,false,STRIDE,13);
                glVertexAttribPointer(5,2,GL_UNSIGNED_SHORT,true,STRIDE,14);
                glDrawElements(GL_TRIANGLES,b.count,GL_UNSIGNED_SHORT,0);
            }
        }
    }

    private static float smooth(double t,double lo,double hi) {
        float f=(float)Math.max(0,Math.min(1,(t-lo)/(hi-lo)));
        return f*f*(3-2*f);
    }
    static void rotate(float[] m,float x,float y,float z) {
        Matrix.rotateM(m,0,z*57.29578f,0,0,1);
        Matrix.rotateM(m,0,y*57.29578f,0,1,0);
        Matrix.rotateM(m,0,x*57.29578f,1,0,0);
    }

    private double previousKick=-1;
    private Game.Weapon previousItem;
    void draw(Blaster.Frame f) {
        glViewport(0,0,f.pixelsX(),f.pixelsY());
        glClear(GL_COLOR_BUFFER_BIT|GL_DEPTH_BUFFER_BIT);
        float half=.0195093f, width=half*f.width()/f.height();
        Matrix.frustumM(projection,0,-width,width,-half,half,.04f,30);
        glUniformMatrix4fv(uProjection,1,false,projection,0);
        for (int i=0;i<9;i+=3) if (f.bots()[i+2]>0) aircraft(f,i);
        glClear(GL_DEPTH_BUFFER_BIT);
        Game.Weapon item=f.weapon();
        boolean rifle=item.rifle(), lob=item.lob();
        boolean sidearm=item.rigged();
        if (bullet==null) bullet=new Mesh("spark");
        double t=f.kick();
        if (sidearm) {
            if (pistol==null) pistol=new Sidearm(assets);
            if (panel==null) panel=new Mesh("panel");
            pistol.draw(f,projection,model);
            glUseProgram(program);
            glUniform4f(uPose,0,0,0,0);
            counter(f.ammo(),item);
            panel.draw(0);
            pistol.barrel(model);
        } else drawLongGunOrGrenade(f,item,lob,rifle,t);
        float flight=(float)(lob ? (t-.21)/.44:t/.14);
        if (flight<0 || flight>1) { previousKick=-1; return; }
        from[1]=lob?-.08f:sidearm?-.081f:.03f;
        from[2]=lob?.13f:-item.muzzle;
        flight(item,lob,rifle,t,flight);
    }

    private void drawLongGunOrGrenade(Blaster.Frame f,Game.Weapon item,boolean lob,boolean rifle,double t) {
        if (equipped!=item) {
            if (body!=null) body.release();
            body=new Mesh("Sidearm/Armory/"+item.ordinal()+".pbw");
            equipped=item;
        }
        String grip=lob?"throw":item.scoped()?"scope":rifle?"long":item.action.equals("wheel")?"revolver":"pistol";
        Mesh kit=grips.computeIfAbsent(grip,k->new Mesh("grip-"+k));
        double r=f.reload()*.9/item.reload;
        float aim=smooth(f.aim(),0,1), hip=1-aim;
        float tilt=smooth(r,0,.24)-smooth(r,.57,.89);
        float drop=smooth(r,.12,.36)-smooth(r,.42,.6);
        float hand=smooth(r,.025,.22)-smooth(r,.61,.83);
        float kick=smooth(t,0,.052)-1.13f*smooth(t,.052,.16)+.13f*smooth(t,.16,.27);
        kick*=item.recoil;
        float slide=smooth(t,0,.048)-smooth(t,.048,.133);
        Matrix.setIdentityM(model,0);
        if (lob) {
            float wind=smooth(t,0,.13)-smooth(t,.13,.25);
            float reach=smooth(t,.13,.27)-smooth(t,.31,.79);
            Matrix.translateM(model,0,.29f+.14f*wind-.23f*reach,-.24f+.24f*reach-.12f*wind,-1.41f-.68f*reach);
            rotate(model,.36f*wind-.46f*reach,.18f,-.22f-.22f*reach);
        } else {
            if (rifle) {
                Matrix.translateM(model,0,.45f*hip,-.222f-.051f*hip,-1.60f+.10f*hip);
                rotate(model,.074f*hip,.265f*hip,.049f*hip);
            } else {
                Matrix.translateM(model,0,.302f*hip,-.17f-.03f*hip,-1.36f-.045f*hip);
                rotate(model,.077f*hip,.337f*hip,.055f*hip);
            }
            float snap=smooth(r,.55,.60)-smooth(r,.60,.67);
            Matrix.translateM(model,0,.139f*tilt,.142f*tilt+.022f*snap+.017f*kick,.058f*kick-.233f*tilt);
            rotate(model,.045f*tilt+.106f*kick,.45f*tilt+.009f*kick,.21f*tilt+.018f*kick);
        }
        Matrix.setIdentityM(joint,0);
        Matrix.translateM(joint,0,-.056f*hand,-.247f*hand-.352f*drop,(rifle?.598f:.139f)*hand+.11f*drop);
        rotate(joint,.04f*hand,-.21f*hand,.18f*hand);
        glUniform4f(uPose,slide,drop,t>=.21 && t<.72 ? 1:0,0);
        glUniform1f(uAimed,aim);
        counter(f.ammo(),item);
        glUniform4f(uAction,0,0,0,0);
        glUniform3f(uMoving,0,-.385f,.114f);
        body.draw(0);
        kit.draw(0);
    }

    private void flight(Game.Weapon item,boolean lob,boolean rifle,double t,float flight) {
        from[3]=1;
        if (t<previousKick || previousKick<0 || previousItem!=item) {
            Matrix.multiplyMV(origin,0,model,0,from,0);
            previousItem=item;
        }
        previousKick=t;
        Matrix.setIdentityM(model,0);
        if (!lob && t<.048) {
            Matrix.translateM(model,0,origin[0],origin[1],origin[2]);
            float radius=(float)(1-t/.048)*(rifle?1.68f:1.18f);
            Matrix.scaleM(model,0,radius,radius,radius*1.9f);
            bullet.draw(2);
            Matrix.setIdentityM(model,0);
        }
        Matrix.translateM(model,0,origin[0]*(1-flight),(origin[1]+(lob?2.7f*flight:0))*(1-flight),
                origin[2]*(1-flight)-7*flight);
        if (lob) Matrix.rotateM(model,0,570*flight,1,0,0);
        Matrix.scaleM(model,0,lob?2.3f:.28f,lob?2.3f:.28f,lob?3.1f:2.1f);
        bullet.draw(lob?3:2);
    }

    private void aircraft(Blaster.Frame f,int i) {
        if (drone==null) drone=new Mesh("aircraft");
        float units=1.95093f/f.height();
        float scale=f.bots()[i+2]*units/.0047f;
        Matrix.setIdentityM(model,0);
        Matrix.translateM(model,0,(f.bots()[i]-f.width()/2)*units,(f.height()/2-f.bots()[i+1])*units,-2);
        Matrix.scaleM(model,0,scale,scale,scale);
        rotate(model,.12f,.43f+.16f*(float)Math.sin(f.now()+i),-.04f+.065f*(float)Math.cos(f.now()*1.2+i));
        // In hull coordinates the player's eye is inverse(model) * [0,0,0,1].
        // Swing the local -X barrel around the undercarriage, independent of yaw.
        Matrix.invertM(inverse,0,model,0);
        float x=inverse[12],y=inverse[13]+.081f,z=inverse[14];
        float len=Matrix.length(x,y,z);
        Matrix.setIdentityM(joint,0);
        Matrix.translateM(joint,0,0,-.081f,0);
        float degrees=(float)Math.toDegrees(Math.acos(Math.max(-1,Math.min(1,-x/len))));
        Matrix.rotateM(joint,0,degrees,0,z==0 && y==0 ? 1:z,-y);
        Matrix.translateM(joint,0,0,.081f,0);
        glUniform4f(uPose,0,0,0,(float)((f.now()*29)%(Math.PI*2)));
        drone.draw(1);
    }
}
