// 非透過・多層パララックス窓シェーダー
//
// 1枚のポリゴン（または薄いボックス）内部で完結するオパーク駆動の窓。
// 視差で隠れていた領域がスライドして現れる「中央1/3切り出し法」により
// テクスチャの引き延ばし（Streaking）を排除し、2層の雲の自動スクロールを加える。
//
// レイヤー構成（手前→奥に lerp で合成）:
//   Layer 3  (中景)    : 遠景の山・街・樹木
//   Layer 2b (遠景・近) : 流れる雲（手前）… 自動 UV スクロール
//   Layer 2  (遠景・奥) : 流れる雲（奥）  … 自動 UV スクロール
//   Layer 1  (最奥)    : 太陽・月などの擬似光源
//   ベース(下地)        : 空＋地面の上下グラデーション（数式補間・境界可変）
Shader "Custom/FogWindow"
{
    Properties
    {
        [Header(Sky Base)]
        _SkyTopColor    ("Sky Top Color",    Color) = (0.20, 0.45, 0.85, 1)
        _SkyBottomColor ("Sky Bottom Color (horizon)", Color) = (0.75, 0.85, 0.95, 1)
        _GroundTopColor    ("Ground Top Color (horizon)", Color) = (0.45, 0.50, 0.40, 1)
        _GroundBottomColor ("Ground Bottom Color",        Color) = (0.20, 0.25, 0.18, 1)
        // 空(上)と地面(下)の境界高さ。窓 UV.y 単位。
        _HorizonHeight ("Horizon Height (sky / ground)", Range(0, 1)) = 0.35

        [Header(Layer 1 Sun Moon)]
        [NoScaleOffset] _SunTex   ("Sun / Moon (RGBA)", 2D) = "black" {}
        _SunColor  ("Sun Color", Color) = (1.0, 0.95, 0.8, 1)
        _SunDepth  ("Sun Depth (parallax)",  Range(0, 0.5)) = 0.45
        _SunEmission ("Sun / Moon Emission Strength", Range(0, 20)) = 0.0

        [Header(Layer 2 Clouds Far)]
        [NoScaleOffset] _CloudTex ("Cloud Far (RGBA)", 2D) = "black" {}
        _CloudColor ("Cloud Far Tint", Color) = (1, 1, 1, 1)
        _CloudDepth ("Cloud Far Depth (parallax)", Range(0, 0.5)) = 0.30
        _CloudSpeed ("Cloud Far Speed (xy)", Vector) = (0.01, 0.0, 0, 0)

        [Header(Layer 2b Clouds Near)]
        [NoScaleOffset] _Cloud2Tex ("Cloud Near (RGBA)", 2D) = "black" {}
        _Cloud2Color ("Cloud Near Tint", Color) = (1, 1, 1, 1)
        _Cloud2Depth ("Cloud Near Depth (parallax)", Range(0, 0.5)) = 0.20
        _Cloud2Speed ("Cloud Near Speed (xy)", Vector) = (0.02, 0.0, 0, 0)

        [Header(Layer 3 Mid Scenery)]
        [NoScaleOffset] _ObjTex ("Mid Scenery (RGBA)", 2D) = "black" {}
        _ObjColor ("Mid Scenery Tint", Color) = (1, 1, 1, 1)
        _ObjDepth ("Object Depth (parallax)", Range(0, 0.5)) = 0.18

        [Header(Glass Surface)]
        [Normal][NoScaleOffset] _GlassNormal ("Glass Normal Map", 2D) = "bump" {}
        _GlassNormalStrength ("Glass Normal Strength", Range(0, 2)) = 0.5
        _GlassGloss ("Glass Gloss (reflection)", Range(0, 1)) = 0.5
        _GlassSpecColor ("Glass Spec Color", Color) = (1, 1, 1, 1)
        // 曇りガラスのブラー強度。大きいほど外の景色がぼやけ、色の塊だけが見える。
        _BlurStrength ("Frost Blur Strength", Range(0, 1)) = 0.0
        // ブラーの最大半径（窓UV単位）。_BlurStrength=1 のときのサンプル円の広さ。
        _BlurRadius ("Frost Blur Radius (UV)", Range(0, 0.3)) = 0.12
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
            float4 _SkyTopColor;
            float4 _SkyBottomColor;
            float4 _GroundTopColor;
            float4 _GroundBottomColor;
            float  _HorizonHeight;

            sampler2D _SunTex;
            float4    _SunColor;
            float     _SunDepth;
            float     _SunEmission;

            sampler2D _CloudTex;
            float4    _CloudColor;
            float     _CloudDepth;
            float4    _CloudSpeed;

            sampler2D _Cloud2Tex;
            float4    _Cloud2Color;
            float     _Cloud2Depth;
            float4    _Cloud2Speed;

            sampler2D _ObjTex;
            float4    _ObjColor;
            float     _ObjDepth;

            sampler2D _GlassNormal;
            float     _GlassNormalStrength;
            float     _GlassGloss;
            float4    _GlassSpecColor;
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
                // 接空間での視線ベクトル（パララックスのスライド量に使用）
                float3 viewDirTS  : TEXCOORD1;
                // 接空間でのライト方向（ガラスのスペキュラに使用）
                float3 lightDirTS : TEXCOORD2;
                float3 worldNormal: TEXCOORD3;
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

                // 視線・ライトをオブジェクト空間へ
                float3 objCamPos   = mul(unity_WorldToObject, float4(_WorldSpaceCameraPos, 1)).xyz;
                float3 objViewDir  = objCamPos - v.vertex.xyz;
                float3 objLightDir = mul((float3x3)unity_WorldToObject, _WorldSpaceLightPos0.xyz);

                // 接空間へ射影
                o.viewDirTS  = float3(dot(objViewDir,  t), dot(objViewDir,  b), dot(objViewDir,  n));
                o.lightDirTS = float3(dot(objLightDir, t), dot(objLightDir, b), dot(objLightDir, n));

                o.worldNormal = UnityObjectToWorldNormal(v.normal);
                return o;
            }

            // 中央1/3切り出し + 視差スライド（横のみタイリング）。
            // 窓 UV(0..1) をテクスチャ中央 1/3 (1/3..2/3) へ写像し、
            // 視差オフセットで隠れていた外側 2/3 をスライド露出させる。
            // 横(U)は Wrap で繰り返し、斜めから覗いても景色が途切れない。
            // 縦(V)はタイリングが不自然なので中央1段(V∈[0,1])の外は Alpha=0 にし、
            // 上下は下地の Sky Base グラデーションを見せる。
            // （テクスチャのインポート設定を Wrap Mode = Repeat にすること）
            // extraScroll は frac で 0..1 に巻き取り精度を確保（現状は未使用・0 渡し）。
            float4 SampleLayer(sampler2D tex, float2 uv, float2 parallax, float2 extraScroll)
            {
                float2 texUV = uv / 3.0 + (1.0 / 3.0) + parallax + frac(extraScroll);
                float4 c = tex2D(tex, texUV);
                // 縦タイリング禁止: 中央1段(V∈[0,1])の外を Alpha=0（横は判定しない）
                c.a *= step(0.0, texUV.y) * step(texUV.y, 1.0);
                return c;
            }

            // 窓 UV(uv) と視差方向(paraDir) を受け取り、空＋全レイヤーを
            // 手前→奥に合成した「ガラス越しの景色」の色を返す。
            // ガラス表面のスペキュラはここには含めない（ブラー対象外のため）。
            // 曇りガラスのブラーは、この関数を少しずつずらした uv で複数回呼び、
            // 結果を平均することで実現する。
            fixed3 ComposeScene(float2 uv, float2 paraDir)
            {
                // ===== ベース（下地）: 空＋地面の上下グラデーション =====
                // _HorizonHeight を境界に、上は空(Top/Bottom)、下は地面(Top/Bottom)。
                // 境界(地平線)で Sky Bottom と Ground Top が接する。
                float horizon = _HorizonHeight;
                fixed3 skyCol    = lerp(_SkyBottomColor.rgb, _SkyTopColor.rgb,
                                        saturate((uv.y - horizon) / max(1.0 - horizon, 1e-3)));
                fixed3 groundCol = lerp(_GroundBottomColor.rgb, _GroundTopColor.rgb,
                                        saturate(uv.y / max(horizon, 1e-3)));
                fixed3 col = (uv.y >= horizon) ? skyCol : groundCol;

                // ===== Layer 1: 太陽・月（最奥・視差最大）=====
                {
                    float2 para = -paraDir * _SunDepth;
                    float4 s = SampleLayer(_SunTex, uv, para, 0);
                    col = lerp(col, s.rgb * _SunColor.rgb, s.a * _SunColor.a);
                    col += s.rgb * _SunColor.rgb * s.a * _SunColor.a * _SunEmission;
                }

                // ===== Layer 2: 流れる雲・奥（自動スクロール・全体タイリング）=====
                // 雲は背景として全体をタイリングさせるため、中央1/3切り出し
                // （SampleLayer）は使わない。窓 UV(0..1) をテクスチャ全体(0..1)へ
                // 写像し、視差は Sun/Moon と同じ符号（-paraDir）、その上に時間
                // スクロールを加算して Wrap で全体を繰り返す。
                {
                    // 全体タイリングのため uv は /3 しない。視差の効きが中央1/3切り出し層の
                    // 1/3 になるので、Sun/Moon と同じ調整幅(奥行き)に揃えるため 3 倍する。
                    float2 para   = -paraDir * _CloudDepth * 3.0;
                    float2 scroll = frac(_CloudSpeed.xy * _Time.y);   // 時間経過で常時加算
                    float2 texUV  = uv + para + scroll;
                    float4 c = tex2D(_CloudTex, texUV);
                    // 縦タイリング禁止: 中央1段(V∈[0,1])の外は Sky Base を見せる（横は Wrap）
                    c.a *= step(0.0, texUV.y) * step(texUV.y, 1.0);
                    col = lerp(col, c.rgb * _CloudColor.rgb, c.a * _CloudColor.a);
                }

                // ===== Layer 2b: 流れる雲・手前（Layer 2 と同手法・別パラメータ）=====
                // 奥の雲より手前に重ねる二層目。視差(奥行き)とスクロール速度を
                // 個別に設定でき、二枚の雲が異なる速さで流れて奥行きを感じさせる。
                {
                    float2 para   = -paraDir * _Cloud2Depth * 3.0;
                    float2 scroll = frac(_Cloud2Speed.xy * _Time.y);
                    float2 texUV  = uv + para + scroll;
                    float4 c = tex2D(_Cloud2Tex, texUV);
                    c.a *= step(0.0, texUV.y) * step(texUV.y, 1.0);
                    col = lerp(col, c.rgb * _Cloud2Color.rgb, c.a * _Cloud2Color.a);
                }

                // ===== Layer 3: 中景（山・街・樹木）=====
                // Sun/Moon と全く同じ実装（視差のみ・動的効果なし）。
                {
                    float2 para = -paraDir * _ObjDepth;
                    float4 o = SampleLayer(_ObjTex, uv, para, 0);
                    col = lerp(col, o.rgb * _ObjColor.rgb, o.a * _ObjColor.a);
                }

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
                // ---- ガラス法線（手前のガラス表面のゆらぎ）----
                float3 glassN = UnpackNormal(tex2D(_GlassNormal, i.uv));
                glassN.xy *= _GlassNormalStrength;
                glassN = normalize(glassN);

                // 視差の基準方向。z で割って傾きに比例したスライド量を得る。
                float3 vDir = normalize(i.viewDirTS);
                float  vz   = max(abs(vDir.z), 1e-3);
                // ガラス法線で視差方向を微妙に屈折させ、奥の景色を歪ませる
                float2 paraDir = (vDir.xy + glassN.xy * 0.05) / vz;

                // ===== ガラス越しの景色（曇りガラスならディスクブラーで平均）=====
                fixed3 col;
                if (_BlurStrength > 0.001)
                {
                    // ブラー半径（窓UV単位）。強いほど色の塊だけが見える曇りガラスに。
                    float radius = _BlurStrength * _BlurRadius;

                    // 画素ごとに回転角をハッシュで散らし、サンプル円の縞を消す。
                    float ang = frac(sin(dot(i.uv, float2(12.9898, 78.233))) * 43758.5453) * 6.2831853;
                    float sa, ca;
                    sincos(ang, sa, ca);
                    float2x2 rot = float2x2(ca, -sa, sa, ca);

                    // 中心 1 サンプル + ディスク 16 サンプルを平均（計 17）。
                    fixed3 sum = ComposeScene(i.uv, paraDir);
                    [unroll]
                    for (int t = 0; t < 16; t++)
                    {
                        float2 off = mul(rot, BLUR_DISK[t]) * radius;
                        sum += ComposeScene(i.uv + off, paraDir);
                    }
                    col = sum / 17.0;
                }
                else
                {
                    col = ComposeScene(i.uv, paraDir);
                }

                // ===== 手前のガラス表面: 微細スペキュラ（実体のない光と空気感）=====
                float3 lDir = normalize(i.lightDirTS);
                float3 vView = normalize(i.viewDirTS);
                float3 h = normalize(lDir + vView);
                float ndoth = saturate(dot(glassN, h));
                float specPower = lerp(8.0, 256.0, _GlassGloss);
                float spec = pow(ndoth, specPower) * _GlassGloss;
                col += _GlassSpecColor.rgb * spec * _LightColor0.rgb;

                return fixed4(col, 1.0);
            }
            ENDCG
        }
    }

    FallBack "Unlit/Texture"
}
