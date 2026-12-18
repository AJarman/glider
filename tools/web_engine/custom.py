# SCons options for Glider's slimmed-down web export template.
# Only what the game uses at runtime is built; see tools/web_engine/build.sh.
# If the game starts using something switched off here (networking, regex,
# navigation, CSG...), turn its module back on or the web build will break.

# platform, target, threads and lto are passed by build.sh: the web
# platform's own defaults override them if they're set here.
production = "yes"
optimize = "size"
debug_symbols = "no"
use_closure_compiler = "yes"

# Text: a Latin-only font, so the small fallback text server (no ICU data).
module_text_server_adv_enabled = "no"
module_text_server_fb_enabled = "yes"
module_msdfgen_enabled = "no"

# Physics: the project uses Godot Physics 3D (the default), not Jolt.
module_jolt_physics_enabled = "no"
module_godot_physics_2d_enabled = "no"

# Import-time only: scenes, textures and meshes are already converted.
module_gltf_enabled = "no"
module_fbx_enabled = "no"
module_jpg_enabled = "no"
module_svg_enabled = "no"
module_tga_enabled = "no"
module_bmp_enabled = "no"
module_hdr_enabled = "no"
module_dds_enabled = "no"
module_ktx_enabled = "no"
module_tinyexr_enabled = "no"
module_astcenc_enabled = "no"
module_basis_universal_enabled = "no"
module_bcdec_enabled = "no"
module_betsy_enabled = "no"
module_cvtt_enabled = "no"
module_etcpak_enabled = "no"
module_meshoptimizer_enabled = "no"
module_xatlas_unwrap_enabled = "no"
module_vhacd_enabled = "no"
module_lightmapper_rd_enabled = "no"
module_glslang_enabled = "no"
module_visual_shader_enabled = "no"

# Audio: Ogg Vorbis music and WAV effects only.
module_mp3_enabled = "no"
module_theora_enabled = "no"
module_interactive_music_enabled = "no"

# Not used: networking, XR, navigation, level tools, scripting extras.
module_enet_enabled = "no"
module_multiplayer_enabled = "no"
module_webrtc_enabled = "no"
module_websocket_enabled = "no"
module_upnp_enabled = "no"
module_jsonrpc_enabled = "no"
module_openxr_enabled = "no"
module_webxr_enabled = "no"
module_mobile_vr_enabled = "no"
module_camera_enabled = "no"
module_navigation_2d_enabled = "no"
module_navigation_3d_enabled = "no"
module_csg_enabled = "no"
module_gridmap_enabled = "no"
module_raycast_enabled = "no"
module_regex_enabled = "no"
module_zip_enabled = "no"
module_objectdb_profiler_enabled = "no"

# Whole engine areas the game doesn't touch.
disable_advanced_gui = "yes"  # dialogs, rich text, code editors, trees...
disable_physics_2d = "yes"
disable_navigation_2d = "yes"
disable_navigation_3d = "yes"
disable_xr = "yes"
brotli = "no"  # only for WOFF2 fonts; ours is TTF
minizip = "no"  # ZIP packs; the game uses .pck
