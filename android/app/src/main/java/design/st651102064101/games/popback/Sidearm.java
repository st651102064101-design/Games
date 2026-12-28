package design.st651102064101.games.popback;

import android.content.res.AssetManager;
import android.graphics.BitmapFactory;
import android.opengl.GLUtils;
import android.opengl.Matrix;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import static android.opengl.GLES20.*;

// AnimatedPistol by JUST and M134 by 1Matzh (CC BY 4.0). Two vec4s per
// joint keep each draw below the GLES 2 minimum of 128 vertex uniforms.
final class Sidearm {
    private static final String VERTEX="""
        attribute vec3 position, normal;
        attribute vec4 tangent, joints, weights;
        attribute vec2 uv;
        uniform mat4 projection, model;
        uniform mediump float compact;
        uniform vec4 palette[112];
        varying highp vec2 texCoord;
        varying mediump vec3 N,T,B,V;
        vec3 rotate(vec4 q,vec3 p) { return p+2.*cross(q.xyz,cross(q.xyz,p)+q.w*p); }
        void main() {
            vec3 p=vec3(0.),n=vec3(0.),t=vec3(0.);
            vec3 bind=position;
            bind.z+=max(0.,-.255-bind.z)*.18*compact;
            for(int i=0;i<4;i++) {
                int id=int(joints[i])*2;
                vec4 q=palette[id], d=palette[id+1];
                p+=weights[i]*(rotate(q,bind)*d.w+d.xyz);
                n+=weights[i]*rotate(q,normal);
                t+=weights[i]*rotate(q,tangent.xyz);
            }
            vec4 eye=model*vec4(p,1.);
            N=normalize(mat3(model)*n);
            T=normalize(mat3(model)*t);
            B=cross(N,T)*tangent.w;
            V=-eye.xyz;
            texCoord=uv;
            gl_Position=projection*eye;
        }
        """;
    private static final String FRAGMENT="""
        precision mediump float;
        varying highp vec2 texCoord;
        varying mediump vec3 N,T,B,V;
        uniform sampler2D albedo, details, finishMap;
        uniform float rotary;
        uniform float steel;
        uniform mediump float compact;
        void main() {
            vec3 rgb=mix(texture2D(albedo,texCoord).rgb,vec3(.529,.569,.592),.19*compact);
            vec3 bump=texture2D(details,texCoord).rgb*2.-1.;
            vec3 n=normalize(N*bump.z+.8*(T*bump.x+B*bump.y));
            vec3 key=normalize(vec3(-.56,.76,.32)),rim=normalize(vec3(.64,.43,-.64));
            vec3 eye=normalize(V);
            vec3 light=vec3(.66)+vec3(.91,.85,.77)*max(0.,dot(n,key))
                        +vec3(.42,.5,.63)*max(0.,dot(n,rim));
            float spec=pow(max(0.,dot(n,normalize(eye+key))),mix(14.,52.,steel));
            float edge=pow(max(0.,1.-abs(dot(n,eye))),3.);
            vec3 surface=rgb*light+spec*mix(.05,.26,steel)+edge*vec3(.04,.05,.06);
            if (rotary>.5) {
                // Match the SceneKit tone response on the original skin
                // texture. Only the weapon has a metallic/roughness map.
                vec3 lit=sqrt(light);
                surface=rgb*lit*.965+spec*.03;
                if (steel>.5) {
                    vec2 finish=texture2D(finishMap,texCoord).gb;
                    float polish=finish.y*(1.-finish.x);
                    float sky=smoothstep(.05,.8,reflect(-eye,n).y);
                    float glint=pow(max(0.,dot(n,normalize(eye+key))),31.+52.*polish);
                    vec3 tint=vec3(.72,.86,1.);
                    vec3 energy=rgb*rgb*light*(.78-.21*finish.y);
                    energy+=tint*(.046*sky+.08*edge)*polish+glint*(.065+.27*polish);
                    surface=sqrt(energy);
                }
            }
            gl_FragColor=vec4(surface,1.);
        }
        """;
    private enum Clip { IDLE, TAKE, START, RUN, END, SHOOT, RELOAD, HIDE }
    private record Mesh(int vertices,int indices,int count,int material,int firstJoint,int jointCount) {}
    private final int program, uProjection,uModel,uPalette,uCompact,uSteel,slide,frame,count;
    private final Mesh[] parts;
    private final float[][] clips;
    private final int[] textures;
    private RotaryMotion drive;
    private final boolean rotary;
    private final float[] pivot,pose,prior,palette;
    private final float[] local=new float[16],world=new float[16];
    private final float[] root=new float[6],start=new float[6];
    private double previous,elapsed,fade,idle,reloadTime,lastShot=-10,lastLoad=-10;
    private float aim;
    private int generation=-1;
    private Clip state=Clip.IDLE;
    private boolean auto;

    Sidearm(AssetManager assets,boolean rotary) {
        this.rotary=rotary;
        String folder=rotary ? "Sidearm/Minigun/":"Sidearm/";
        clips=new float[rotary ? RotaryMotion.Clip.values().length:Clip.values().length][];
        textures=new int[rotary ? 5:8];
        program=glCreateProgram();
        glAttachShader(program,ModelRenderer.shader(GL_VERTEX_SHADER,VERTEX));
        glAttachShader(program,ModelRenderer.shader(GL_FRAGMENT_SHADER,FRAGMENT));
        String[] names={"position","normal","tangent","uv","joints","weights"};
        for (int i=0;i<names.length;i++) glBindAttribLocation(program,i,names[i]);
        glLinkProgram(program);
        int[] ok=new int[1];
        glGetProgramiv(program,GL_LINK_STATUS,ok,0);
        if (ok[0]==0) throw new IllegalStateException(glGetProgramInfoLog(program));
        glUseProgram(program);
        uProjection=glGetUniformLocation(program,"projection");
        uCompact=glGetUniformLocation(program,"compact");
        uModel=glGetUniformLocation(program,"model");
        uPalette=glGetUniformLocation(program,"palette[0]");
        uSteel=glGetUniformLocation(program,"steel");
        glUniform1i(glGetUniformLocation(program,"albedo"),1);
        glUniform1i(glGetUniformLocation(program,"details"),2);
        glUniform1i(glGetUniformLocation(program,"finishMap"),3);
        glUniform1f(glGetUniformLocation(program,"rotary"),rotary ? 1:0);
        glGenTextures(textures.length,textures,0);
        glActiveTexture(GL_TEXTURE1);
        for(int i=0;i<textures.length;i++) {
            String name=rotary && i==4 ? folder+"orm2.jpg":folder+(i%2==0?"base":"normal")+(1+i/2)+".jpg";
            try (var input=assets.open(name)) {
                var image=BitmapFactory.decodeStream(input);
                if (image==null) throw new IOException(name);
                glBindTexture(GL_TEXTURE_2D,textures[i]);
                glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_MIN_FILTER,GL_LINEAR_MIPMAP_LINEAR);
                glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_MAG_FILTER,GL_LINEAR);
                GLUtils.texImage2D(GL_TEXTURE_2D,0,image,0);
                glGenerateMipmap(GL_TEXTURE_2D);
                image.recycle();
            } catch(IOException ex) { throw new IllegalStateException(name,ex); }
        }
        glActiveTexture(GL_TEXTURE0);
        try (var stream=assets.open(folder+(rotary ? "m134.rig":"pistol.rig"))) {
            ByteBuffer input=ByteBuffer.allocateDirect(stream.available()).order(ByteOrder.LITTLE_ENDIAN);
            byte[] buffer=new byte[32768];
            for(int n;(n=stream.read(buffer))!=-1;) input.put(buffer,0,n);
            input.flip();
            if(input.getInt()!=(rotary ? 0x32524250:0x31524250)) throw new IOException("Rig format");
            count=input.getInt();
            if(rotary ? count!=60:count>56) throw new IOException("Bone palette overflow");
            parts=new Mesh[input.getInt()];
            slide=input.getInt();
            frame=input.getInt();
            pivot=floats(input,count*3);
            for (int i=0;i<parts.length;i++) {
                int material=input.getInt(), vertices=input.getInt(), indices=input.getInt();
                // The M134's 54 arm joints and 6 mechanical joints have
                // disjoint weights. Localise indices for each GPU upload.
                int first=rotary && material==2 ? slide:0;
                int size=rotary && first==0 ? slide:count-first;
                if (size>56) throw new IOException("Part palette overflow");
                if (first>0) for (int v=0;v<vertices;v++) {
                    int at=input.position()+v*68+48;
                    for(int j=0;j<4;j++) input.put(at+j,(byte)Math.max(0,(input.get(at+j)&255)-first));
                }
                int[] ids=new int[2];
                glGenBuffers(2,ids,0);
                glBindBuffer(GL_ARRAY_BUFFER,ids[0]);
                glBufferData(GL_ARRAY_BUFFER,vertices*68,input,GL_STATIC_DRAW);
                input.position(input.position()+vertices*68);
                glBindBuffer(GL_ELEMENT_ARRAY_BUFFER,ids[1]);
                glBufferData(GL_ELEMENT_ARRAY_BUFFER,indices*2,input,GL_STATIC_DRAW);
                input.position(input.position()+indices*2);
                parts[i]=new Mesh(ids[0],ids[1],indices,material,first,size);
            }
            for(int i=0;i<clips.length;i++) clips[i]=floats(input,input.getInt()*count*8);
            if(input.hasRemaining()) throw new IOException("Unexpected animation data");
        } catch(IOException ex) { throw new IllegalStateException(folder+" rig",ex); }
        pose=java.util.Arrays.copyOf(clips[0],count*8);
        prior=new float[pose.length];
        palette=new float[pose.length];
    }

    private static float[] floats(ByteBuffer input,int size) {
        float[] a=new float[size];
        input.asFloatBuffer().get(a);
        input.position(input.position()+size*4);
        return a;
    }

    private void begin(Clip next,double seconds) {
        System.arraycopy(pose,0,prior,0,pose.length);
        System.arraycopy(root,0,start,0,6);
        state=next;
        elapsed=0;
        fade=seconds;
    }

    private void update(Blaster.Frame f) {
        boolean fresh=generation!=f.generation();
        double dt=fresh || f.paused()?0:Math.min(.1,Math.max(0,f.now()-previous));
        previous=f.now();
        elapsed+=dt;
        idle+=dt;
        if (rotary) {
            if (fresh) {
                drive=new RotaryMotion();
                generation=f.generation();
                lastShot=lastLoad=-10;
            }
            double at=f.now()-f.kick(), load=f.now()-f.reload();
            boolean firing=at>lastShot+.0001 && f.kick()<.3;
            boolean loading=load>lastLoad+.0001 && f.reload()<f.weapon().reload;
            lastShot=at;
            lastLoad=load;
            if (drive.advance(f.now(),f.walking(),f.aimed(),f.paused(),f.reduced(),
                    firing,loading,f.inspect(),f.sprint())) System.arraycopy(pose,0,prior,0,pose.length);
            samplePose(drive.clip.ordinal(),(float)drive.phase,drive.blend);
            float hip=1-drive.aim;
            float lift=drive.clip==RotaryMotion.Clip.RELOAD ? (float)Math.sin(drive.phase*Math.PI):0;
            Matrix.setIdentityM(world,0);
            Matrix.translateM(world,0,.206f+.494f*hip-.307f*lift,-.47f-.061f*hip+.012f*lift,
                    -1.095f-.21f*hip+.32f*lift);
            // Undo roll before solving yaw and pitch to the tracer endpoint.
            float roll=.022f+.05f*hip;
            double x=world[12]*Math.cos(roll)+world[13]*Math.sin(roll);
            double y=world[13]*Math.cos(roll)-world[12]*Math.sin(roll);
            double depth=7+world[14];
            ModelRenderer.rotate(world,(float)Math.atan2(-y,Math.hypot(x,depth)),
                    (float)Math.atan2(x,depth)-.135f*lift,roll);
            return;
        }
        if (fresh) {
            generation=f.generation();
            aim=f.aim();
            lastShot=lastLoad=-10;
            begin(aim>0 ? Clip.IDLE:Clip.TAKE,0);
        }
        if (f.paused() || f.reduced()) {
            aim=f.paused()?1:f.aim();
            sample(Clip.IDLE,0,1);
            return;
        }
        double shotAt=f.now()-f.kick(), loadAt=f.now()-f.reload();
        boolean shot=shotAt>lastShot+.0001 && f.kick()<.3;
        boolean load=loadAt>lastLoad+.0001 && f.reload()<f.weapon().reload;
        if(shot || load) {
            lastShot=shotAt;
            lastLoad=loadAt;
            auto=shot && load;
            reloadTime=f.weapon().reload-(auto?.10:0);
            begin(shot ? Clip.SHOOT:Clip.RELOAD,state==Clip.IDLE?.025:.09);
            elapsed=shot?f.kick():f.reload();
        }
        boolean moving=f.walking() && !f.aimed();
        if ((state==Clip.START || state==Clip.RUN) && !moving) begin(Clip.END,.14);
        if (state==Clip.IDLE && moving) begin(Clip.START,.08);
        if (state==Clip.TAKE && f.aimed()) begin(Clip.IDLE,.08);
        double length=switch(state) {
            case TAKE -> .50;
            case START -> .36;
            case RUN -> 2.35;
            case END -> f.aimed()?.21:.42;
            case SHOOT -> auto?.10:.30;
            case RELOAD -> reloadTime;
            case HIDE -> .42;
            case IDLE -> 1;
        };
        double phase=elapsed/length;
        if (state==Clip.RUN) phase%=1;
        else if (phase>=1 && state!=Clip.IDLE) {
            if (state==Clip.SHOOT && auto) {
                begin(Clip.RELOAD,.08);
                elapsed=Math.max(0,f.reload()-.10);
            } else if (state==Clip.START) begin(Clip.RUN,0);
            else begin(Clip.IDLE,.08);
            phase=state==Clip.RELOAD ? elapsed/reloadTime:0;
        }
        if (state==Clip.SHOOT && auto) phase*=.32;
        boolean ads=f.aimed() && state!=Clip.RELOAD && state!=Clip.END;
        aim=Math.min(1,Math.max(0,aim+(float)dt*(ads?6:-6)));
        sample(state,(float)Math.min(1,phase),fade>0?(float)Math.min(1,elapsed/fade):1);
    }

    // Normalized quaternion interpolation, always taking the shorter arc.
    private void mix(float[] a,int i,float[] b,int j,float t,int dst) {
        float dot=0;
        for(int k=0;k<4;k++) dot+=a[i+k]*b[j+k];
        float sign=dot<0?-1:1,norm=0;
        for(int k=0;k<4;k++) {
            float v=(1-t)*a[i+k]+t*sign*b[j+k];
            pose[dst+k]=v;
            norm+=v*v;
        }
        float inv=(float)(1/Math.sqrt(norm));
        for(int k=0;k<4;k++) pose[dst+k]*=inv;
        for(int k=4;k<8;k++) pose[dst+k]=(1-t)*a[i+k]+t*b[j+k];
    }

    private void samplePose(int index,float phase,float blend) {
        float[] keys=clips[index];
        float f=phase*(keys.length/pose.length-1);
        int a=(int)f*pose.length, b=Math.min(a+pose.length,keys.length-pose.length);
        for(int j=0;j<count;j++) {
            int i=j*8;
            mix(keys,a+i,keys,b+i,f-(int)f,i);
            if (blend<1) mix(prior,i,pose,i,blend,i);
            if (rotary && j==frame) {
                // Receiver quaternion times a continuous local Z rotation.
                int k=slide*8;
                float sn=(float)Math.sin(drive.spin*.5), cs=(float)Math.cos(drive.spin*.5);
                pose[i]=pose[k]*cs+pose[k+1]*sn;
                pose[i+1]=pose[k+1]*cs-pose[k]*sn;
                pose[i+2]=pose[k+2]*cs+pose[k+3]*sn;
                pose[i+3]=pose[k+3]*cs-pose[k+2]*sn;
            }
            float x=pose[i], y=pose[i+1], z=pose[i+2], w=pose[i+3];
            float px=pivot[3*j], py=pivot[3*j+1], pz=pivot[3*j+2];
            float dx=2*(y*pz-z*py), dy=2*(z*px-x*pz), dz=2*(x*py-y*px);
            float s=pose[i+7];
            System.arraycopy(pose,i,palette,i,8);
            palette[i+4]-=s*(px+w*dx+y*dz-z*dy);
            palette[i+5]-=s*(py+w*dy+z*dx-x*dz);
            palette[i+6]-=s*(pz+w*dz+x*dy-y*dx);
        }
    }

    private void sample(Clip clip,float phase,float blend) {
        samplePose(clip.ordinal(),phase,blend);
        float raised=clip==Clip.RUN?1:clip==Clip.START?phase:clip==Clip.END?1-phase:0;
        float load=clip==Clip.RELOAD?(float)Math.sin(phase*Math.PI):0;
        float ready=1-aim*aim*(3-2*aim);
        float sway=clip==Clip.IDLE?(float)Math.sin(idle*2.2)*.006f:0;
        root[0]=.375f*ready-.34f*raised-.32f*load;
        root[1]=-.19f*ready+.10f*load+sway*ready;
        root[2]=-1.10f-.21f*ready-.37f*raised-.44f*load;
        root[3]=.115f*ready;
        root[4]=.30f*ready-.26f*raised-.24f*load;
        root[5]=.11f*ready;
        for (int i=0;i<6;i++) root[i]=start[i]+blend*(root[i]-start[i]);
        Matrix.setIdentityM(world,0);
        Matrix.translateM(world,0,root[0],root[1],root[2]);
        ModelRenderer.rotate(world,root[3],root[4],root[5]);
    }

    private void applyBank(float angle) {
        // Prepend a camera-space Z rotation, including the model translation.
        float c=(float)Math.cos(angle), s=(float)Math.sin(angle);
        for(int col=0;col<16;col+=4) {
            float x=world[col], y=world[col+1];
            world[col]=c*x-s*y;
            world[col+1]=s*x+c*y;
        }
    }

    // The display is mounted to the moving slide. The flash follows the barrel.
    private void transform(float[] out,int j) {
        int i=8*j;
        float x=palette[i],y=palette[i+1],z=palette[i+2],w=palette[i+3],s=palette[i+7];
        Matrix.setIdentityM(local,0);
        local[0]=s*(1-2*(y*y+z*z)); local[4]=s*2*(x*y-z*w); local[8]=s*2*(x*z+y*w);
        local[1]=s*2*(x*y+z*w); local[5]=s*(1-2*(x*x+z*z)); local[9]=s*2*(y*z-x*w);
        local[2]=s*2*(x*z-y*w); local[6]=s*2*(y*z+x*w); local[10]=s*(1-2*(x*x+y*y));
        System.arraycopy(palette,i+4,local,12,3);
        Matrix.multiplyMM(out,0,world,0,local,0);
    }
    void barrel(float[] out) { transform(out,rotary ? slide:frame); }

    void draw(Blaster.Frame f,float[] projection,float[] panel) {
        update(f);
        applyBank(f.bank());
        glUseProgram(program);
        glUniformMatrix4fv(uProjection,1,false,projection,0);
        glUniformMatrix4fv(uModel,1,false,world,0);
        if (rotary) {
            glActiveTexture(GL_TEXTURE3);
            glBindTexture(GL_TEXTURE_2D,textures[4]);
        } else glUniform4fv(uPalette,count*2,palette,0);
        for (Mesh m:parts) {
            if (rotary) glUniform4fv(uPalette,m.jointCount*2,palette,m.firstJoint*8);
            glUniform1f(uSteel,m.material==(rotary ? 2:4) ? 1:0);
            glUniform1f(uCompact,m.material==4 && f.weapon()==Game.Weapon.P12?1:0);
            for(int i=0;i<2;i++) {
                glActiveTexture(GL_TEXTURE1+i);
                glBindTexture(GL_TEXTURE_2D,textures[(m.material-1)*2+i]);
            }
            glBindBuffer(GL_ARRAY_BUFFER,m.vertices);
            glBindBuffer(GL_ELEMENT_ARRAY_BUFFER,m.indices);
            glVertexAttribPointer(0,3,GL_FLOAT,false,68,0);
            glVertexAttribPointer(1,3,GL_FLOAT,false,68,12);
            glVertexAttribPointer(2,4,GL_FLOAT,false,68,24);
            glVertexAttribPointer(3,2,GL_FLOAT,false,68,40);
            glVertexAttribPointer(4,4,GL_UNSIGNED_BYTE,false,68,48);
            glVertexAttribPointer(5,4,GL_FLOAT,false,68,52);
            glDrawElements(GL_TRIANGLES,m.count,GL_UNSIGNED_SHORT,0);
        }
        glActiveTexture(GL_TEXTURE0);
        transform(panel,slide);
        if (rotary) {
            Matrix.translateM(panel,0,.171f,.208f,-.347f);
            ModelRenderer.rotate(panel,-.52f,-.11f,0);
            Matrix.scaleM(panel,0,1.02f,1.02f,1.02f);
        } else {
            Matrix.translateM(panel,0,0,-.084f,.003f);
            Matrix.scaleM(panel,0,1.05f,1.05f,1.05f);
        }
    }
}
