from pathlib import Path
import json,re
root=Path("ios/Sources")
watch=root/"WatchView.swift"
s=watch.read_text()
media=json.loads("{\"Pelican\":{\"icon\":\"https://is1-ssl.mzstatic.com/image/thumb/Purple221/v4/41/24/a6/4124a689-dae1-8305-8788-cb34cf0ee0ca/AppIcon-0-0-1x_U007epad-0-0-0-1-0-0-85-220.png/512x512bb.jpg\",\"screenshots\":[\"https://is1-ssl.mzstatic.com/image/thumb/PurpleSource221/v4/86/9d/71/869d71d9-e1a4-feba-0010-a557be018cd3/6.7__1.png/320x480bb.jpg\",\"https://is1-ssl.mzstatic.com/image/thumb/PurpleSource221/v4/0f/d8/18/0fd818b5-9a09-9bd0-47ee-5e35970b799a/6.7__2.png/320x480bb.jpg\",\"https://is1-ssl.mzstatic.com/image/thumb/PurpleSource221/v4/29/eb/b1/29ebb121-a3a1-48f7-23a9-2794f331cc5d/6.7__3.png/320x480bb.jpg\",\"https://is1-ssl.mzstatic.com/image/thumb/PurpleSource221/v4/b4/39/68/b43968ea-0a8d-ad5f-4422-46164abba313/6.7__4.png/320x480bb.jpg\"]},\"MyRadar\":{\"icon\":\"https://is1-ssl.mzstatic.com/image/thumb/Purple221/v4/7c/b8/13/7cb8134d-9c51-1c4a-c6d7-1fb52de54e3b/MyRadarIOS-0-0-1x_U007epad-0-1-0-sRGB-85-220.png/512x512bb.jpg\",\"screenshots\":[\"https://is1-ssl.mzstatic.com/image/thumb/PurpleSource211/v4/0b/4c/81/0b4c811a-f14f-0c8c-74bc-46246dd173c3/1_iphone6Plus_1.jpg/392x696bb.jpg\",\"https://is1-ssl.mzstatic.com/image/thumb/PurpleSource221/v4/1d/97/82/1d97820c-77d3-5c02-740b-8e879de8427e/2_iphone6Plus_2.jpg/392x696bb.jpg\",\"https://is1-ssl.mzstatic.com/image/thumb/PurpleSource221/v4/d9/45/d3/d945d3cf-fd9b-b860-79b6-537e9eb89994/3_iphone6Plus_3.jpg/392x696bb.jpg\",\"https://is1-ssl.mzstatic.com/image/thumb/PurpleSource221/v4/89/99/af/8999afc4-0f8f-8136-e17f-e2dafcaade97/4_iphone6Plus_4.jpg/392x696bb.jpg\"]},\"Brave\":{\"icon\":\"https://is1-ssl.mzstatic.com/image/thumb/Purple211/v4/76/65/8e/76658e02-770b-e49a-bf53-a2e4ad37fc0b/AppIcon-0-0-1x_U007epad-0-1-85-220.png/512x512bb.jpg\",\"screenshots\":[\"https://is1-ssl.mzstatic.com/image/thumb/PurpleSource211/v4/4f/24/d0/4f24d006-1ef9-8a0a-0148-eb1e75d1ecb3/iPhone_8_-_Screen_1_-_Portrait.png/392x696bb.png\",\"https://is1-ssl.mzstatic.com/image/thumb/PurpleSource221/v4/b3/fe/cb/b3fecbb9-876a-a6ca-caab-4c6b427a7fea/iPhone_8_-_Screen_2_-_Portrait.png/392x696bb.png\",\"https://is1-ssl.mzstatic.com/image/thumb/PurpleSource221/v4/1d/65/fc/1d65fc92-edd2-4c9d-de1f-07df7a1b61a2/iPhone_8_-_Screen_3_-_Portrait.png/392x696bb.png\",\"https://is1-ssl.mzstatic.com/image/thumb/PurpleSource221/v4/29/06/05/29060532-1831-f99a-b7dc-ea5388ebd9af/iPhone_8_-_Screen_5_-_Portrait.png/392x696bb.png\"]},\"Pocket Casts\":{\"icon\":\"https://is1-ssl.mzstatic.com/image/thumb/Purple221/v4/df/d9/71/dfd971cb-277f-90e7-e255-a13ef9e448f3/AppIcon-0-0-1x_U007epad-0-1-0-0-sRGB-0-85-220.png/512x512bb.jpg\",\"screenshots\":[\"https://is1-ssl.mzstatic.com/image/thumb/PurpleSource211/v4/2b/fd/b7/2bfdb71c-4ac6-175d-0904-36de9e1570ab/1.png/320x480bb.jpg\",\"https://is1-ssl.mzstatic.com/image/thumb/PurpleSource221/v4/40/1b/4f/401b4faa-3404-d98f-b7c1-0ee69b72b51c/2.png/320x480bb.jpg\",\"https://is1-ssl.mzstatic.com/image/thumb/PurpleSource221/v4/33/fe/89/33fe89b7-f892-5057-b28e-54c121217d8d/3.png/320x480bb.jpg\",\"https://is1-ssl.mzstatic.com/image/thumb/PurpleSource221/v4/2a/a9/79/2aa97982-902e-0870-07b2-cd2af6b500a5/4.png/320x480bb.jpg\"]},\"Waze\":{\"icon\":\"https://is1-ssl.mzstatic.com/image/thumb/Purple221/v4/e3/47/c5/e347c531-78b2-1933-7a21-eef3dc85da25/AppIcon-0-0-1x_U007epad-0-1-0-85-220.png/512x512bb.jpg\",\"screenshots\":[\"https://is1-ssl.mzstatic.com/image/thumb/PurpleSource221/v4/65/54/e5/6554e54a-854b-8270-2d6d-ca73cb449412/98def561-b8fc-4650-8946-15239d81a878_Usecase_01.jpg/392x696bb.jpg\",\"https://is1-ssl.mzstatic.com/image/thumb/PurpleSource221/v4/81/df/ed/81dfedae-d72e-a25d-24e7-2f43b64ab618/cf7d60dc-7f33-474b-ab60-bd3b9ff24dc0_Usecase_02.jpg/392x696bb.jpg\",\"https://is1-ssl.mzstatic.com/image/thumb/PurpleSource221/v4/c7/04/84/c70484a3-4301-f9cf-9716-a95e0ac6bc8a/ff02c3c6-aaf3-439e-98e2-328fd053fe98_Usecase_03.jpg/392x696bb.jpg\",\"https://is1-ssl.mzstatic.com/image/thumb/PurpleSource221/v4/ff/8d/20/ff8d2076-abdd-5705-23de-129db40b0532/63513f6f-9f7e-41bd-837a-60446b30594d_Usecase_08.jpg/392x696bb.jpg\"]},\"WireGuard\":{\"icon\":\"https://is1-ssl.mzstatic.com/image/thumb/Purple116/v4/18/dd/92/18dd9277-aed3-f744-453f-0a9cb9c66f0e/AppIcon-1x_U007emarketing-0-7-0-85-220.png/512x512bb.jpg\",\"screenshots\":[\"https://is1-ssl.mzstatic.com/image/thumb/Purple113/v4/51/b6/93/51b693db-0de5-fb56-6c46-1a069644cc17/mzl.wklfkvba.png/392x696bb.png\",\"https://is1-ssl.mzstatic.com/image/thumb/Purple113/v4/7d/1e/05/7d1e05dc-7c57-47da-8a8e-7d7f86fc5639/mzl.igptsrmk.png/392x696bb.png\",\"https://is1-ssl.mzstatic.com/image/thumb/Purple123/v4/d4/83/ee/d483eef4-b92a-5dbd-e054-260f5753e7e7/mzl.fqpkqhdm.png/392x696bb.png\",\"https://is1-ssl.mzstatic.com/image/thumb/Purple113/v4/22/b0/cd/22b0cd83-2b16-a0b8-636a-d40c09521a21/mzl.rtfmjpgn.png/392x696bb.png\"]}}")
def edit(old,new):
    global s
    assert s.count(old)==1,(old[:100],s.count(old))
    s=s.replace(old,new,1)
anchor='    private let suggestedCatalogIcons = [\n'
assert all(f'        "{name}":' not in s[s.index(anchor):s.index("    private func suggestedIcon(")] for name in media)
edit(anchor, anchor+"\n".join("        "+json.dumps(n)+": "+json.dumps(v["icon"])+"," for n,v in media.items())+"\n")
# Bundled icons already shown in suggested list should be reused in all individual cards.
edit('    private func suggestedIcon(name: String, bundleID: String, source: String) -> some View {',
'''    private let suggestedBundledIcons = ["Harbor": "HarborSuggestedIcon", "MovieBoxPro": "MovieBoxProSuggestedIcon", "Minis": "MinisSuggestedIcon", "KeyReach": "KeyReachSuggestedIcon"]

    private func suggestedIcon(name: String, bundleID: String, source: String) -> some View {''')
edit('        let bundledIcons = ["Harbor": "HarborSuggestedIcon", "MovieBoxPro": "MovieBoxProSuggestedIcon", "Minis": "MinisSuggestedIcon", "KeyReach": "KeyReachSuggestedIcon"]\n','')
edit('?? bundledIcons[name].flatMap { UIImage(named: $0) }','?? suggestedBundledIcons[name].flatMap { UIImage(named: $0) }')
edit('let iconData = name == "KeyReach" ? UIImage(named: "KeyReachSuggestedIcon")?.pngData() : nil','let iconData = suggestedBundledIcons[name].flatMap { UIImage(named: $0)?.pngData() }')
watch.write_text(s)
q=root/"PublisherShowcases.json"
cards=json.loads(q.read_text())
for name,v in media.items():
    rows=[c for c in cards if c["name"]==name]
    assert len(rows)==1 and "apps.apple.com/" in rows[0]["source"],name
    row=rows[0]
    # Refresh iPhone images first; preserve existing unique extra screenshots.
    row["screenshots"]=list(dict.fromkeys(v["screenshots"]+row["screenshots"]))
    assert len(row["screenshots"])>=4 and all(x.startswith("https://is1-ssl.mzstatic.com/") for x in row["screenshots"]),name
q.write_text(json.dumps(cards,ensure_ascii=False,indent=2)+"\n")
start=s.index('private let suggestedApps = [')
end=s.index('private let featuredNames',start)
store_names=re.findall(r'\("([^"]+)",\s*"[^"]*",\s*"https://apps\.apple\.com/[^"]+"\)',s[start:end])
m=s[s.index(anchor):s.index("    private let suggestedBundledIcons")]
assert len(store_names)>=9
for name in store_names:
    assert f'"{name}": "https://' in m,("Missing App Store icon",name)
assert 'suggestedCatalogIcons[name].flatMap { publicURL($0) }' in s[s.index("private func suggestedIcon("):s.index("private func suggestedAppRow(")]
assert 'suggestedCatalogIcons[name].flatMap { publicURL($0) }' in s[s.index("private func suggestedShowcase("):s.index("private func candidateShowcase(")]
print("Verified official App Store artwork for",len(store_names),"suggested apps; six updated cards have four or more official screenshots.")
