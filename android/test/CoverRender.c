#include <stdio.h>
#include <assert.h>
#include <stdlib.h>
#include <EGL/egl.h>
#include <GLES2/gl2.h>
int shader(const char *name,GLenum kind) {
    char *src=calloc(1,65536), info[1024];
    FILE *f=fopen(name,"r"); fread(src,1,65535,f); fclose(f);
    int id=glCreateShader(kind),ok=0;
    glShaderSource(id,1,(const GLchar**)&src,NULL);
    glCompileShader(id);
    glGetShaderiv(id,GL_COMPILE_STATUS,&ok);
    if(!ok) {glGetShaderInfoLog(id,sizeof info,NULL,info);puts(info);exit(1);}
    free(src);
    return id;
}
int main(void) {
    EGLDisplay d=eglGetDisplay(EGL_DEFAULT_DISPLAY);
    EGLint n;
    assert(eglInitialize(d,NULL,NULL));
    EGLConfig config;
    EGLint attrs[]={EGL_SURFACE_TYPE,EGL_PBUFFER_BIT,EGL_RENDERABLE_TYPE,EGL_OPENGL_ES2_BIT,EGL_RED_SIZE,8,EGL_GREEN_SIZE,8,EGL_BLUE_SIZE,8,EGL_ALPHA_SIZE,8,EGL_NONE};
    assert(eglChooseConfig(d,attrs,&config,1,&n)&&n==1);
    EGLint surface[]={EGL_WIDTH,8,EGL_HEIGHT,8,EGL_NONE};
    EGLSurface s=eglCreatePbufferSurface(d,config,surface);
    EGLint ver[]={EGL_CONTEXT_CLIENT_VERSION,2,EGL_NONE};
    EGLContext c=eglCreateContext(d,config,EGL_NO_CONTEXT,ver);
    assert(eglMakeCurrent(d,s,s,c));
    printf("%s\n",glGetString(GL_RENDERER));
    int program=glCreateProgram(),ok;
    glAttachShader(program,shader("VERTEX",GL_VERTEX_SHADER));
    glAttachShader(program,shader("FRAGMENT",GL_FRAGMENT_SHADER));
    glLinkProgram(program);
    glGetProgramiv(program,GL_LINK_STATUS,&ok);
    if(!ok) {char info[1024];glGetProgramInfoLog(program,sizeof info,NULL,info);puts(info);return 2;}
    glUseProgram(program);
    float quad[]={-16000,-16000,-8000,16000,-16000,-8000,-16000,16000,-8000,16000,16000,-8000};
    int pos=glGetAttribLocation(program,"position");
    glEnableVertexAttribArray(pos);glVertexAttribPointer(pos,3,GL_FLOAT,0,0,quad);
    glVertexAttrib3f(glGetAttribLocation(program,"normal"),0,0,1);
    glVertexAttrib3f(glGetAttribLocation(program,"color"),1,1,1);
    float mat[]={1,0,0,0,0,1,0,0,0,0,1,0,0,0,0,1};
    #define U(x) glGetUniformLocation(program,#x)
    glUniformMatrix4fv(U(projection),1,GL_FALSE,mat);
    glUniformMatrix4fv(U(model),1,GL_FALSE,mat);
    glUniform1i(U(kind),1);
    glUniform1i(U(roomDepth),6);
    glUniform1f(U(depthBias),.04);
    unsigned tex;
    glGenTextures(1,&tex);glActiveTexture(GL_TEXTURE6);
    glBindTexture(GL_TEXTURE_2D,tex);
    glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_MIN_FILTER,GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_MAG_FILTER,GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_WRAP_S,GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D,GL_TEXTURE_WRAP_T,GL_CLAMP_TO_EDGE);
    unsigned short depths[]={500,500,500,3000,0,3000,3000,3000};
    glTexImage2D(GL_TEXTURE_2D,0,GL_LUMINANCE_ALPHA,4,2,0,GL_LUMINANCE_ALPHA,GL_UNSIGNED_BYTE,depths);
    for(int i=0;i<4;i++){
        glUniform1f(U(rangeM),i==3?0:2);
        float zoom=i==2?1.5:1;
        glUniform3f(U(viewportZoom),8,8,zoom);
        glUniform2f(U(originUV),i==1?1:0,i==1?0:1);
        glUniform2f(U(axisU),i==1?-1:1,0);
        glUniform2f(U(axisV),0,i==1?1:-1);
        glClear(GL_COLOR_BUFFER_BIT);
        glDrawArrays(GL_TRIANGLE_STRIP,0,4);
        unsigned char out[256];
        glReadPixels(0,0,8,8,GL_RGBA,GL_UNSIGNED_BYTE,out);
        assert(glGetError()==GL_NO_ERROR);
        int drawn=0;
        for(int y=0;y<8;y++)for(int x=0;x<8;x++){
            float u=((x+.5f)/8-.5f)/zoom+.5f, v=((y+.5f)/8-.5f)/zoom+.5f;
            int index=(int)(4*(i==1?1-u:u))+4*(int)(2*(i==1?v:1-v));
            int covered=i!=3 && depths[index]==500;
            int pixel=out[4*(8*y+x)+3]>0;
            if(covered==pixel) {printf("FAIL i=%d x=%d y=%d expected cover %d got alpha %d\n",i,x,y,covered,pixel); return 3;}
            drawn+=pixel;
        }
        printf("PASS scenario %d visible %d / 64\n",i,drawn);
    }
}
