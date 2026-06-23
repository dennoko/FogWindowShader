// 非透過・多層パララックス窓シェーダー
//
// 1枚のポリゴン（または薄いボックス）内部で完結するオパーク駆動の窓。
// 視差で隠れていた領域がスライドして現れる「中央1/3切り出し法」により
// テクスチャの引き延ばし（Streaking）を排除し、雲の自動スクロールと
// 草木の風揺れ（ピクセルシェーダー内 UV エミュレーション）を加える。
//
// レイヤー構成（手前→奥に lerp で合成）:
//   Layer 4 (近景) : 窓直近の草木  … サイン波による疑似揺れ
//   Layer 3 (中景) : 遠景の山・街・樹木
//   Layer 2 (遠景) : 流れる雲      … 自動 UV スクロール
//   Layer 1 (最奥) : 太陽・月などの擬似光源
//   ベース(下地)   : 空の上下グラデーション（数式補間）
Shader "Custom/FogWindow"
{
    Properties
    {
        [Header(Sky Base)]
        _SkyTopColor    ("Sky Top Color",    Color) = (0.20, 0.45, 0.85, 1)
        _SkyBottomColor ("Sky Bottom Color", Color) = (0.75, 0.85, 0.95, 1)

        [Header(Layer 1 Sun Moon)]
        [NoScaleOffset] _SunTex   ("Sun / Moon (RGBA)", 2D) = "black" {}
        _SunColor  ("Sun Color", Color) = (1.0, 0.95, 0.8, 1)
        _SunDepth  ("Sun Depth (parallax)",  Range(0, 0.5)) = 0.45

        [Header(Layer 2 Clouds)]
        [NoScaleOffset] _CloudTex ("Cloud (RGBA)", 2D) = "black" {}
        _CloudColor ("Cloud Tint", Color) = (1, 1, 1, 1)
        _CloudDepth ("Cloud Depth (parallax)", Range(0, 0.5)) = 0.30
        _CloudSpeed ("Cloud Speed (xy)", Vector) = (0.01, 0.0, 0, 0)

        [Header(Layer 3 Mid Scenery)]
        [NoScaleOffset] _ObjTex ("Mid Scenery (RGBA)", 2D) = "black" {}
        _ObjColor ("Mid Scenery Tint", Color) = (1, 1, 1, 1)
        _ObjDepth ("Object Depth (parallax)", Range(0, 0.5)) = 0.18

        [Header(Layer 4 Near Plants)]
        [NoScaleOffset] _PlantTex ("Near Plant (RGBA)", 2D) = "black" {}
        _PlantColor   ("Plant Tint", Color) = (1, 1, 1, 1)
        _PlantDepth   ("Plant Depth (parallax)", Range(0, 0.5)) = 0.08
        _WindSpeed    ("Wind Speed (period)", Range(0, 8))   = 1.5
        _WindStrength ("Wind Strength (max sway)", Range(0, 0.1)) = 0.02

        [Header(Glass Surface)]
        [Normal][NoScaleOffset] _GlassNormal ("Glass Normal Map", 2D) = "bump" {}
        _GlassNormalStrength ("Glass Normal Strength", Range(0, 2)) = 0.5
        _GlassGloss ("Glass Gloss (reflection)", Range(0, 1)) = 0.5
        _GlassSpecColor ("Glass Spec Color", Color) = (1, 1, 1, 1)
        _BlurStrength ("Blur Strength", Range(0, 1)) = 0.0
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

            sampler2D _SunTex;
            float4    _SunColor;
            float     _SunDepth;

            sampler2D _CloudTex;
            float4    _CloudColor;
            float     _CloudDepth;
            float4    _CloudSpeed;

            sampler2D _ObjTex;
            float4    _ObjColor;
            float     _ObjDepth;

            sampler2D _PlantTex;
            float4    _PlantColor;
            float     _PlantDepth;
            float     _WindSpeed;
            float     _WindStrength;

            sampler2D _GlassNormal;
            float     _GlassNormalStrength;
            float     _GlassGloss;
            float4    _GlassSpecColor;
            float     _BlurStrength;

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

            // 中央1/3切り出し + 視差スライド。
            // 窓 UV(0..1) をテクスチャ中央 1/3 (1/3..2/3) へ写像し、
            // 視差オフセットで隠れていた外側 2/3 をスライド露出させる。
            // 範囲 0..1 を超えたサンプルはマスクで Alpha=0（フチの引き延ばし防止）。
            //
            // extraScroll（雲のスクロールや草木の揺れ）は時間で無限に増加し得るため、
            // マスク判定には含めない。マスクは「窓写像＋視差」位置のみで決め、
            // スクロール分はテクスチャの繰り返し（Wrap）で流す。
            float4 SampleLayer(sampler2D tex, float2 uv, float2 parallax, float2 extraScroll)
            {
                // 視差で実際に窓へ現れる位置（フチの引き延ばし判定はこれで行う）
                float2 baseUV = uv / 3.0 + (1.0 / 3.0) + parallax;
                // 実サンプル位置。スクロール分は frac で 0..1 に巻き取り Wrap で流す。
                float2 texUV  = baseUV + frac(extraScroll);

                float4 c = tex2D(tex, texUV);

                // [0,1] の外を完全カット（clamp/tiling による線の伸びを防止）
                // ※ スクロールを除いた baseUV で判定する
                float2 inside = step(0.0, baseUV) * step(baseUV, 1.0);
                float mask = inside.x * inside.y;
                c.a *= mask;
                return c;
            }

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

                // ===== ベース（下地）: 空の上下グラデーション =====
                fixed3 col = lerp(_SkyBottomColor.rgb, _SkyTopColor.rgb, saturate(i.uv.y));

                // ===== Layer 1: 太陽・月（最奥・視差最大）=====
                {
                    float2 para = -paraDir * _SunDepth;
                    float4 s = SampleLayer(_SunTex, i.uv, para, 0);
                    col = lerp(col, s.rgb * _SunColor.rgb, s.a * _SunColor.a);
                }

                // ===== Layer 2: 流れる雲（自動スクロール・全体タイリング）=====
                // 雲は背景として全体をタイリングさせるため、中央1/3切り出し
                // （SampleLayer）は使わない。窓 UV(0..1) をテクスチャ全体(0..1)へ
                // 写像し、視差は Sun/Moon と同じ符号（-paraDir）、その上に時間
                // スクロールを加算して Wrap で全体を繰り返す。
                {
                    float2 para   = -paraDir * _CloudDepth;
                    float2 scroll = frac(_CloudSpeed.xy * _Time.y);   // 時間経過で常時加算
                    float2 texUV  = i.uv + para + scroll;
                    float4 c = tex2D(_CloudTex, texUV);
                    col = lerp(col, c.rgb * _CloudColor.rgb, c.a * _CloudColor.a);
                }

                // ===== Layer 3: 中景（山・街・樹木）=====
                // Sun/Moon と全く同じ実装（視差のみ・動的効果なし）。
                {
                    float2 para = -paraDir * _ObjDepth;
                    float4 o = SampleLayer(_ObjTex, i.uv, para, 0);
                    col = lerp(col, o.rgb * _ObjColor.rgb, o.a * _ObjColor.a);
                }

                // ===== Layer 4: 近景の草木（風揺れ）=====
                // 視差は Sun/Moon と同じ符号（-paraDir）で統一し、その上に
                // サイン波による左右の揺れだけを加算する。
                {
                    float2 para = -paraDir * _PlantDepth;
                    // 根本(UV.y=0)は動かさず、上部ほど揺れ幅を大きく。
                    float heightFactor = saturate(i.uv.y);
                    float sway = sin(_Time.y * _WindSpeed + i.uv.y * 3.0)
                               * _WindStrength * heightFactor;
                    float4 p = SampleLayer(_PlantTex, i.uv, para, float2(sway, 0));
                    col = lerp(col, p.rgb * _PlantColor.rgb, p.a * _PlantColor.a);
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
