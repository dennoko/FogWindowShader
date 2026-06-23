// 非透過・視線方向サンプリング窓シェーダー
//
// 1枚のポリゴン内部で完結するオパーク駆動の窓。窓を「無限遠パノラマへの
// ポータル」とみなし、フラグメントごとの視線方向を球面座標(方位角/仰角)へ
// 写像してサンプリングする。方位角は atan2 由来で有界なため、左右の急角度
// (グレージング)でも従来の tan(=vDir.xy/vDir.z) のような発散・過敏化・
// テクスチャ反復が起きず、横に振ると景色が 360 度連続してパンする。
//
// レイヤー構成（手前→奥に lerp で合成）:
//   雲 4層 (遠景)       : 共有1テクスチャを Tint/Depth/Speed/Offset 別で重ねる
//   Layer 1  (最奥)     : 太陽・月などの擬似光源（方位/仰角空間に配置）
//   ベース(下地)         : 空＋地面の上下グラデーション（仰角駆動・境界可変）
Shader "Custom/FogWindow"
{
    Properties
    {
        [Header(View Mapping)]
        // 視線の角度(ラジアン)→パノラマUV の変換係数。大きいほど少しの角度で
        // 大きく景色が流れる（≒ズームアウト）。符号を反転したい場合は負値に。
        _PanScale  ("Panorama Pan Scale (Horizontal)", Range(-2, 2)) = 0.5
        _PanScaleV ("Panorama Pan Scale (Vertical)",   Range(-2, 2)) = 0.7

        [Header(Sky Base)]
        _SkyTopColor    ("Sky Top Color",    Color) = (0.20, 0.45, 0.85, 1)
        _SkyBottomColor ("Sky Bottom Color (horizon)", Color) = (0.75, 0.85, 0.95, 1)
        _GroundTopColor    ("Ground Top Color (horizon)", Color) = (0.45, 0.50, 0.40, 1)
        _GroundBottomColor ("Ground Bottom Color",        Color) = (0.20, 0.25, 0.18, 1)
        // 空(上)と地面(下)の境界高さ。仰角座標 v(正面=0.5)における境界位置。
        // 0 で正面中央、正で地平線が上(空が狭く)、負で下(空が広く)。見上げ/見下ろし
        // で仰角 el が変化し境界も自然に上下するため、別途の視差量は不要。
        _HorizonHeight ("Horizon Height (elevation)", Range(-1, 1)) = 0.0

        [Header(Layer 1 Sun Moon)]
        [NoScaleOffset] _SunTex   ("Sun / Moon (RGBA)", 2D) = "black" {}
        _SunColor  ("Sun Color", Color) = (1.0, 0.95, 0.8, 1)
        // 層分離用の有界パララックス係数（視線の傾き tilt に対する流れ量）。
        _SunDepth  ("Sun Depth (parallax)",  Range(0, 0.5)) = 0.10
        _SunEmission ("Sun / Moon Emission Strength", Range(0, 20)) = 0.0
        _SunOffset ("Sun Offset (XY in angle-uv)", Vector) = (0, 0, 0, 0)
        _SunScale  ("Sun Scale (XY)", Vector) = (1, 1, 1, 1)

        [Header(Clouds (shared texture, 4 layers))]
        // 4層の雲が共有する1枚のテクスチャ（Wrap Mode = Repeat 推奨）。
        // 各層は Tint / Depth / Speed / Offset を個別に持ち、同じ絵から
        // 別々の雲帯として重なり合うことでテクスチャを節約しつつ表現を豊かにする。
        [NoScaleOffset] _CloudTex ("Cloud (RGBA, shared)", 2D) = "black" {}

        // Layer 1（最奥の雲）
        _Cloud1Color  ("Cloud 1 Tint", Color) = (1, 1, 1, 1)
        _Cloud1Depth  ("Cloud 1 Depth (parallax)", Range(0, 0.5)) = 0.34
        _Cloud1Speed  ("Cloud 1 Speed (xy)", Vector) = (0.008, 0.0, 0, 0)
        _Cloud1Offset ("Cloud 1 Offset (XY)", Vector) = (0, 0, 0, 0)

        // Layer 2
        _Cloud2Color  ("Cloud 2 Tint", Color) = (1, 1, 1, 1)
        _Cloud2Depth  ("Cloud 2 Depth (parallax)", Range(0, 0.5)) = 0.28
        _Cloud2Speed  ("Cloud 2 Speed (xy)", Vector) = (0.013, 0.0, 0, 0)
        _Cloud2Offset ("Cloud 2 Offset (XY)", Vector) = (0.25, 0.1, 0, 0)

        // Layer 3
        _Cloud3Color  ("Cloud 3 Tint", Color) = (1, 1, 1, 1)
        _Cloud3Depth  ("Cloud 3 Depth (parallax)", Range(0, 0.5)) = 0.22
        _Cloud3Speed  ("Cloud 3 Speed (xy)", Vector) = (0.020, 0.0, 0, 0)
        _Cloud3Offset ("Cloud 3 Offset (XY)", Vector) = (0.5, 0.2, 0, 0)

        // Layer 4（最も手前の雲）
        _Cloud4Color  ("Cloud 4 Tint", Color) = (1, 1, 1, 1)
        _Cloud4Depth  ("Cloud 4 Depth (parallax)", Range(0, 0.5)) = 0.16
        _Cloud4Speed  ("Cloud 4 Speed (xy)", Vector) = (0.030, 0.0, 0, 0)
        _Cloud4Offset ("Cloud 4 Offset (XY)", Vector) = (0.75, 0.35, 0, 0)

        [Header(Glass Blur)]
        // 曇りガラスのブラー強度。大きいほど外の景色がぼやけ、色の塊だけが見える。
        _BlurStrength ("Frost Blur Strength", Range(0, 1)) = 0.0
        // ブラーの最大半径（角度ラジアン単位）。_BlurStrength=1 のときのサンプル円の広さ。
        _BlurRadius ("Frost Blur Radius (angle)", Range(0, 0.3)) = 0.12
    }

    SubShader
    {
        Tags { "RenderType" = "Opaque" "Queue" = "Geometry" }
        LOD 200

        Pass
        {
            Tags { "LightMode" = "ForwardBase" }
            Cull Back
            ZWrite On

            CGPROGRAM
            #pragma vertex   vert
            #pragma fragment frag
            #pragma multi_compile_fwdbase
            #pragma target 3.0

            #include "UnityCG.cginc"
            #include "Lighting.cginc"

            // --- Properties ---
            float  _PanScale;
            float  _PanScaleV;

            float4 _SkyTopColor;
            float4 _SkyBottomColor;
            float4 _GroundTopColor;
            float4 _GroundBottomColor;
            float  _HorizonHeight;

            sampler2D _SunTex;
            float4    _SunColor;
            float     _SunDepth;
            float     _SunEmission;
            float4    _SunOffset;
            float4    _SunScale;

            sampler2D _CloudTex;
            float4    _Cloud1Color;
            float     _Cloud1Depth;
            float4    _Cloud1Speed;
            float4    _Cloud1Offset;

            float4    _Cloud2Color;
            float     _Cloud2Depth;
            float4    _Cloud2Speed;
            float4    _Cloud2Offset;

            float4    _Cloud3Color;
            float     _Cloud3Depth;
            float4    _Cloud3Speed;
            float4    _Cloud3Offset;

            float4    _Cloud4Color;
            float     _Cloud4Depth;
            float4    _Cloud4Speed;
            float4    _Cloud4Offset;

            float     _BlurStrength;
            float     _BlurRadius;

            struct appdata
            {
                float4 vertex  : POSITION;
                float3 normal  : NORMAL;
                float4 tangent : TANGENT;
                float2 uv      : TEXCOORD0;
            };

            struct v2f
            {
                float4 pos        : SV_POSITION;
                float2 uv         : TEXCOORD0;
                // 接空間での視線ベクトル（方位角・仰角の算出に使用）
                float3 viewDirTS  : TEXCOORD1;
            };

            v2f vert (appdata v)
            {
                v2f o;
                o.pos = UnityObjectToClipPos(v.vertex);
                o.uv  = v.uv;

                // TBN 行列（オブジェクト空間）の構築
                float3 n = normalize(v.normal);
                float3 t = normalize(v.tangent.xyz);
                float3 b = cross(n, t) * v.tangent.w * unity_WorldTransformParams.w;

                // 視線（フラグメント→カメラ）をオブジェクト空間へ
                float3 objCamPos   = mul(unity_WorldToObject, float4(_WorldSpaceCameraPos, 1)).xyz;
                float3 objViewDir  = objCamPos - v.vertex.xyz;

                // 接空間へ射影
                o.viewDirTS  = float3(dot(objViewDir,  t), dot(objViewDir,  b), dot(objViewDir,  n));
                return o;
            }

            // 雲1層分の合成。共有テクスチャ _CloudTex を、視線の方位角 az / 仰角 el を
            // パノラマUVへ写像してサンプリングする。横(U)は Wrap で 360 連続パン、
            // 縦(V)は中央1段(V∈[0,1])の外を Alpha=0 にして下地を見せる。
            // 層分離は tilt(=視線の傾き, 有界) × depth による飽和型パララックスで再現する。
            // scroll は時間経過の常時加算、offset は同じ絵の別部分を見せて被りを避ける。
            fixed3 BlendCloud(fixed3 col, float2 ang, float2 tilt,
                              float4 tint, float depth, float2 speed, float2 offset)
            {
                float2 uv;
                uv.x = 0.5 + ang.x * _PanScale  + offset.x + frac(speed.x * _Time.y) + depth * tilt.x;
                uv.y = 0.5 + ang.y * _PanScaleV + offset.y + frac(speed.y * _Time.y) + depth * tilt.y;
                float4 c = tex2D(_CloudTex, uv);
                // 縦タイリング禁止: 中央1段(V∈[0,1])の外を Alpha=0（横は判定しない＝Wrap）
                c.a *= step(0.0, uv.y) * step(uv.y, 1.0);
                return lerp(col, c.rgb * tint.rgb, c.a * tint.a);
            }

            // 方位角 az / 仰角 el(と視線の傾き tilt)を受け取り、空＋全レイヤーを
            // 手前→奥に合成した「ガラス越しの景色」の色を返す。atan2 等の重い計算は
            // ここには含めず frag で1回だけ行い、ブラーでは ang をずらして呼ぶだけにする。
            fixed3 ComposeScene(float2 ang, float2 tilt)
            {
                float az = ang.x;
                float el = ang.y;

                // ===== ベース（下地）: 空＋地面の上下グラデーション（仰角駆動）=====
                // 仰角 el を縦座標 v(正面=0.5)へ写像し、_HorizonHeight を境界に
                // 上を空、下を地面で塗り分ける。見上げ/見下ろしで el が動き境界も自然に上下。
                float v = 0.5 + el * _PanScaleV;
                float horizon = 0.5 + _HorizonHeight * 0.5;
                fixed3 skyCol    = lerp(_SkyBottomColor.rgb, _SkyTopColor.rgb,
                                        saturate((v - horizon) / max(1.0 - horizon, 1e-3)));
                fixed3 groundCol = lerp(_GroundBottomColor.rgb, _GroundTopColor.rgb,
                                        saturate(v / max(horizon, 1e-3)));
                fixed3 col = (v >= horizon) ? skyCol : groundCol;

                // ===== Layer 1: 太陽・月（方位/仰角空間にスプライト配置）=====
                {
                    // 角度→UV へ写像した位置に _SunOffset/_SunScale でスプライトを配置。
                    float2 sang  = float2(az * _PanScale, el * _PanScaleV);
                    float2 sunUV = (sang - _SunOffset.xy) / max(_SunScale.xy, 0.0001) + 0.5 + _SunDepth * tilt;
                    float4 s = tex2D(_SunTex, sunUV);
                    // タイリング防止 (U, V両方の範囲外で Alpha = 0)
                    s.a *= step(0.0, sunUV.x) * step(sunUV.x, 1.0) * step(0.0, sunUV.y) * step(sunUV.y, 1.0);
                    col = lerp(col, s.rgb * _SunColor.rgb, s.a * _SunColor.a);
                    col += s.rgb * _SunColor.rgb * s.a * _SunColor.a * _SunEmission;
                }

                // ===== 雲4層（共有テクスチャ・自動スクロール・パノラマ写像）=====
                // 1枚の _CloudTex を Tint/Depth/Speed/Offset の異なる4層として
                // 奥→手前の順に重ねる。Depth が大きいほど傾きに応じて大きく流れる。
                col = BlendCloud(col, ang, tilt, _Cloud1Color, _Cloud1Depth, _Cloud1Speed.xy, _Cloud1Offset.xy);
                col = BlendCloud(col, ang, tilt, _Cloud2Color, _Cloud2Depth, _Cloud2Speed.xy, _Cloud2Offset.xy);
                col = BlendCloud(col, ang, tilt, _Cloud3Color, _Cloud3Depth, _Cloud3Speed.xy, _Cloud3Offset.xy);
                col = BlendCloud(col, ang, tilt, _Cloud4Color, _Cloud4Depth, _Cloud4Speed.xy, _Cloud4Offset.xy);

                return col;
            }

            // 曇りガラスのブラー用、単位円内に分布する Poisson サンプル点（16点）。
            // 1中心 + 16ディスクで計17サンプル。各画素で回転させ縞（バンディング）を散らす。
            static const float2 BLUR_DISK[16] =
            {
                float2(-0.326, -0.406), float2(-0.840, -0.074), float2(-0.696,  0.457),
                float2(-0.203,  0.621), float2( 0.962, -0.195), float2( 0.473, -0.480),
                float2( 0.519,  0.767), float2( 0.185, -0.893), float2( 0.507,  0.064),
                float2( 0.896,  0.412), float2(-0.322, -0.933), float2(-0.792, -0.598),
                float2( 0.080,  0.245), float2(-0.480,  0.140), float2( 0.270, -0.180),
                float2( 0.140,  0.560)
            };

            fixed4 frag (v2f i) : SV_Target
            {
                // 視線（奥方向）を接空間で求める。正面 = (0,0,-1)。
                float3 S = normalize(-i.viewDirTS);
                // 方位角 az(-PI..PI, 有界) / 仰角 el(-PI/2..PI/2)。tan のような発散がない。
                float  az = atan2(S.x, -S.z);
                float  el = atan2(S.y, length(S.xz));
                // 層分離用の有界パララックス係数（|S|=1 なので tilt は [-1,1]）。
                float2 tilt = S.xy;

                // ===== ガラス越しの景色（曇りガラスならディスクブラーで平均）=====
                fixed3 col;
                if (_BlurStrength > 0.001)
                {
                    // ブラー半径（角度ラジアン単位）。強いほど色の塊だけが見える曇りガラスに。
                    float radius = _BlurStrength * _BlurRadius;

                    // 画素ごとに回転角をハッシュで散らし、サンプル円の縞を消す。
                    float a = frac(sin(dot(i.uv, float2(12.9898, 78.233))) * 43758.5453) * 6.2831853;
                    float sa, ca;
                    sincos(a, sa, ca);
                    float2x2 rot = float2x2(ca, -sa, sa, ca);

                    // 中心 1 サンプル + ディスク 16 サンプルを角度空間で平均（計 17）。
                    fixed3 sum = ComposeScene(float2(az, el), tilt);
                    [unroll]
                    for (int t = 0; t < 16; t++)
                    {
                        float2 off = mul(rot, BLUR_DISK[t]) * radius;
                        sum += ComposeScene(float2(az, el) + off, tilt);
                    }
                    col = sum / 17.0;
                }
                else
                {
                    col = ComposeScene(float2(az, el), tilt);
                }

                return fixed4(col, 1.0);
            }
            ENDCG
        }
    }

    FallBack "Unlit/Texture"
    CustomEditor "FogWindowEditor"
}
