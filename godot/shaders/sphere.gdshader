shader_type spatial;
render_mode unshaded;
#include "res://shaders/finish.gdshaderinc"

varying vec3 local_normal;
varying vec3 local_view;
varying vec3 local_light;
varying vec4 finish;

void vertex(){
 local_normal=NORMAL;
 mat3 to_local=transpose(mat3(MODELVIEW_MATRIX));
 local_view=to_local*(-(MODELVIEW_MATRIX*vec4(VERTEX,1.)).xyz);
 local_light=to_local*vec3(.3,1.,.5);
 finish=vec4(COLOR.rgb,INSTANCE_CUSTOM.x);
}
void fragment(){
 ALBEDO=rubber(normalize(local_normal),normalize(local_view),normalize(local_light),finish.w,finish.rgb);
}
