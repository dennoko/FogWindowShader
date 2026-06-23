// 非透過・多層パララックス窓シェーダー
//
// 1枚のポリゴン（または薄いボックス）内部で完結するオパーク駆動の窓。
// 視差で隠れていた領域がスライドして現れる「中央1/3切り出し法」により
// テクスチャの引き延ばし（Streaking）を排除し、4層の雲の自動スクロールを加える。
//
// レイヤー構成（手前→奥に lerp で合成）:
//   Layer 3  (中景)     : 遠景の山・街・樹木
//   雲 4層 (遠景)       : 共有1テクスチャを Tint/Depth/Speed/Offset 別で
//                         奥→手前に4枚重ねる … 自動 UV スクロール
//   Layer 1  (最奥)     : 太陽・月などの擬似光源
//   ベース(下地)         : 空＋地面の上下グラデーション（数式補間・境界可変）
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
        _HorizonHeight ("Horizon Height (sky / ground)", Range(-1, 1)) = 0.35
        // 水平線(境界)の視差量。覗き込む角度に応じて境界が上下にスライドする。
        // 大きくすると、見上げれば地平線が窓外へ消えて全面が空に、少し見下ろせば
        // 全面が地面になる。深度を強く効かせたいので調整幅を広く取る。
        _HorizonDepth  ("Horizon Depth (parallax)", Range(0, 5)) = 1.0

        [Header(Layer 1 Sun Moon)]
        [NoScaleOffset] _SunTex   ("Sun / Moon (RGBA)", 2D) = "black" {}
        _SunColor  ("Sun Color", Color) = (1.0, 0.95, 0.8, 1)
        _SunDepth  ("Sun Depth (parallax)",  Range(0, 0.5)) = 0.45
        _SunEmission ("Sun / Moon Emission Strength", Range(0, 20)) = 0.0
        _SunOffset ("Sun Offset (XY)", Vector) = (0, 0, 0, 0)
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
            float  _HorizonDepth;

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
                // 接空間での視線ベクトル（パララックスのスライド量に使用）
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

                // 視線・ライトをオブジェクト空間へ
                float3 objCamPos   = mul(unity_WorldToObject, float4(_WorldSpaceCameraPos, 1)).xyz;
                float3 objViewDir  = objCamPos - v.vertex.xyz;

                // 接空間へ射影
                o.viewDirTS  = float3(dot(objViewDir,  t), dot(objViewDir,  b), dot(objViewDir,  n));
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

            // 雲1層分の合成。共有テクスチャ _CloudTex を、層ごとの
            // Tint / Depth / Speed / Offset で全体タイリング（中央1/3切り出しは
            // 使わない）してブレンドする。視差は Sun/Moon と同符号(-paraDir)で、
            // 全体写像のため視差の効きが中央1/3層の1/3になるぶん 3 倍する。
            // 縦(V)は中央1段(V∈[0,1])の外を Alpha=0 にして下地を見せ、横は Wrap。
            // 同じ絵でも Offset/Speed/Depth を変えれば別々の雲帯として重なる。
            fixed3 BlendCloud(fixed3 col, float2 uv, float2 paraDir,
                              float4 tint, float depth, float2 speed, float2 offset)
            {
                float2 para   = -paraDir * depth * 3.0;
                float2 scroll = frac(speed * _Time.y);   // 時間経過で常時加算
                float2 texUV  = uv - offset + para + scroll;
                float4 c = tex2D(_CloudTex, texUV);
                c.a *= step(0.0, texUV.y) * step(texUV.y, 1.0);
                return lerp(col, c.rgb * tint.rgb, c.a * tint.a);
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
                // 水平線は最奥の「景物」なので視差で上下にスライドさせる。符号は奥側
                // レイヤー（Sun/Obj）が +paraDir.y 方向に流れるのと揃える。
                float horizon = _HorizonHeight + paraDir.y * _HorizonDepth;
                fixed3 skyCol    = lerp(_SkyBottomColor.rgb, _SkyTopColor.rgb,
                                        saturate((uv.y - horizon) / max(1.0 - horizon, 1e-3)));
                fixed3 groundCol = lerp(_GroundBottomColor.rgb, _GroundTopColor.rgb,
                                        saturate(uv.y / max(horizon, 1e-3)));
                fixed3 col = (uv.y >= horizon) ? skyCol : groundCol;

                // ===== Layer 1: 太陽・月（最奥・視差最大）=====
                {
                    float2 para = -paraDir * _SunDepth;
                    float2 baseUV = uv / 3.0 + (1.0 / 3.0);
                    // 0除算を防ぐため max で保護し、中心 (0.5, 0.5) を基準としてスケーリング
                    float2 sunUV = (baseUV - 0.5 - _SunOffset.xy) / max(_SunScale.xy, 0.0001) + 0.5 + para;
                    float4 s = tex2D(_SunTex, sunUV);
                    // タイリング防止 (U, V両方の範囲外で Alpha = 0)
                    s.a *= step(0.0, sunUV.x) * step(sunUV.x, 1.0) * step(0.0, sunUV.y) * step(sunUV.y, 1.0);
                    col = lerp(col, s.rgb * _SunColor.rgb, s.a * _SunColor.a);
                    col += s.rgb * _SunColor.rgb * s.a * _SunColor.a * _SunEmission;
                }

                // ===== 雲4層（共有テクスチャ・自動スクロール・全体タイリング）=====
                // 1枚の _CloudTex を Tint/Depth/Speed/Offset の異なる4層として
                // 奥→手前の順に重ねる。Depth が大きいほど奥（視差で大きく流れる）、
                // 各 Offset で同じ絵の別の部分を見せて被りを避ける。
                col = BlendCloud(col, uv, paraDir, _Cloud1Color, _Cloud1Depth, _Cloud1Speed.xy, _Cloud1Offset.xy);
                col = BlendCloud(col, uv, paraDir, _Cloud2Color, _Cloud2Depth, _Cloud2Speed.xy, _Cloud2Offset.xy);
                col = BlendCloud(col, uv, paraDir, _Cloud3Color, _Cloud3Depth, _Cloud3Speed.xy, _Cloud3Offset.xy);
                col = BlendCloud(col, uv, paraDir, _Cloud4Color, _Cloud4Depth, _Cloud4Speed.xy, _Cloud4Offset.xy);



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
                // 視差の基準方向。z で割って傾きに比例したスライド量を得る。
                float3 vDir = normalize(i.viewDirTS);
                float  vz   = max(abs(vDir.z), 1e-3);
                float2 paraDir = vDir.xy / vz;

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

                return fixed4(col, 1.0);
            }
            ENDCG
        }
    }

    FallBack "Unlit/Texture"
}
