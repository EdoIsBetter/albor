#!/usr/bin/env python3
"""The icons in Yab's vendored panel code, drawn from Lucide.

Yab draws its interface with the Central Icon System, whose licence doesn't allow use outside Yab. Albor keeps
Yab's names (so no call site changes) and draws each from Lucide (ISC; some icons Feather's, MIT), Albor's set.
Rewrites, in place, only the drawings in:
  vendor/{YabOriginal,YabAIPanel}/Sources/YabDesign/Glyphs.swift
  vendor/YabOriginal/Sources/Fast/{IconMarks,SpaceIconArt,Tidy}.swift
  the agent's raised hand, in vendor/*/Sources/Fast/AgentFace.swift and AlborResources/PageScripts/site-items.js
StepMarks.swift (the moving marks of a step) and AgentConnect.swift's lock are drawn from Lucide by hand.

lucide.json holds the Lucide shapes used here (name -> [[tag, attributes], ...]). To take a new icon:
  python3 scripts/albor/icons/gen_yab.py --lucide <node_modules>/lucide-react/dist/esm/icons
Run: python3 scripts/albor/icons/gen_yab.py [--root <checkout>]
"""
import json, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))

# Yab's name -> Lucide's. "name!" is filled; "name[0,2]" takes some of its parts; "a|b" lays two on one square;
# "=" starts a drawing of our own (elements, on Lucide's grid and stroke).
X = 'M9.17 7.76 12 10.59l2.83-2.83 1.41 1.41L13.41 12l2.83 2.83-1.41 1.41L12 13.41l-2.83 2.83-1.41-1.41L10.59 12 7.76 9.17z'
SOLID = 'stroke-width="0" fill="#000" fill-rule="evenodd"'
GLYPHS = """
application.database=database application.table=table application.frame=app-window application.transfer=arrow-up-down
application.cloud=cloud text.viewfinder=scan-text visual.intelligence=scan-eye sticker=sticker square.cursor=square-mouse-pointer
devices=monitor-smartphone cursor.click=mouse-pointer-click keyboard=keyboard scroll=mouse terminal=square-terminal user=user-round
robot=bot brain=brain browser.tabs=panel-top paperclip.central=paperclip capture.screen=scan square.arrow.out=square-arrow-out-up-right
copy=copy arrow.rotate=rotate-cw page.text=file-text cursor=mouse-pointer-2 hourglass=hourglass checklist=list-checks
macwindow.on.rectangle=picture-in-picture-2 brand.apple.intelligence=sparkles bookmark=bookmark
sidebar.left=panel-left sidebar.right=panel-right sidebar.left.round=panel-left sidebar.right.round=panel-right
arrow.counterclockwise=rotate-ccw arrow.clockwise=rotate-cw bell=bell puzzlepiece.extension=puzzle cloud.upload=cloud-upload
xmark=x minus=minus incognito=hat-glasses eye=eye person.2=users-round translate=languages bubble.sparkle=message-circle|sparkle.small
questionmark.circle=circle-question-mark suitcase=briefcase ladybug=bug quote.bubble=message-square-quote mappin=map-pin phone=phone
text.shorter=fold-vertical text.longer=unfold-vertical summary=text-align-start calendar.add=calendar-plus eye.slash=eye-off
speaker.wave.2.fill=speaker.solid|volume-2[1,2] speaker.slash.fill=speaker.solid|volume-x[1,2] music.note=music-2 music.note.2=music
storefront=store folder=folder gearshape=settings folder.fill=folder! pin=pin pin.fill=pin! magnifyingglass=search
xmark.circle.fill=x.solid address.bar=app-window window.cursor=app-window arrow.up.left.and.arrow.down.right=maximize-2
rectangle.split.2x1=columns-2 rectangle.split.3x1=columns-3 key=key-round arrow.down.circle=circle-arrow-down hand.raised=hand
heart=heart info.circle=info command=command colorpalette=palette paintbrush=paintbrush paintpalette=palette
play.fill=play! pause.fill=pause! gobackward.15=rotate-ccw|fifteen goforward.15=rotate-cw|fifteen gobackward.arrow=rotate-ccw
goforward.arrow=rotate-cw skip.15=fifteen forward.end.fill=skip-forward! backward.end.fill=skip-back! speaker.body=volume-2[0]
speaker.wave.inner=volume-2[1] speaker.wave.outer=volume-2[2] speaker.cross=volume-x[1,2] speaker.body.fill=speaker.solid
speaker.wave.inner.fill=volume-2[1] speaker.wave.outer.fill=volume-2[2] speaker.xmark=volume-x[1,2] slider.horizontal.2.square=settings-2
slider.horizontal.2=sliders-horizontal link=link touchid=fingerprint-pattern lock=lock lock.open=lock-open checkmark=check mic=mic
video=video doc=file ellipsis=ellipsis plus.tab=plus plus.rectangle.on.rectangle=copy-plus clock=history
arrow.uturn.backward=undo-2 printer=printer plus.square.on.square=copy-plus pip=picture-in-picture-2 rectangle.dashed=square-dashed
bolt=zap paperclip=paperclip plus=plus chevron.left=chevron-left chevron.right=chevron-right chevron.up=chevron-up
chevron.down=chevron-down arrow.left=arrow-left arrow.right=arrow-right arrow.down=arrow-down arrow.up.right=arrow-up-right
arrow.up.forward=arrow-up-right bag=shopping-bag chevron.up.chevron.down=chevrons-up-down list.bullet=list globe=globe
pin.slash=pin-off folder.badge.plus=folder-plus exclamationmark.triangle.fill=triangle.solid envelope=mail envelope.fill=mail.solid
paintpalette.fill=palette doc.text.fill=doc.solid chevron.left.forwardslash.chevron.right=code-xml airplane=plane message.fill=message-circle!
number=hash mountain.2.fill=mountain! key.fill=key.solid archivebox=archive bookmark.fill=bookmark! hand.raised.fill=hand.solid
exclamationmark=mark.alert spark=sparkle feedback=message-square-plus hand=hand bubble=message-circle video.slash=video-off
screen.share=screen-share screen.share.stop=screen-share-off mic.slash=mic-off phone.down=phone-off calendar=calendar
calendar.today=calendar-days shield=shield macwindow=app-window-mac checkmark.shield=shield-check
location=map-pin clipboard=clipboard face.smiling=smile banknote=banknote calculator.operations=calculator calculator=calculator
curlybraces=braces doc.on.doc=copy markdown=file-code doc.text=file-text doc.badge.ellipsis=file-clock captions.bubble=captions
exclamationmark.triangle=triangle-alert person=user-round photo=image bookmark.check=bookmark-check tag=tag bookmark.slash=bookmark-off
folder.bookmark=folder-bookmark trash=trash-2 arrow.uturn.forward=redo-2 tray.and.arrow.down=download paintbrush.fill=paintbrush
checkmark.shield.fill=shield-check pause=pause puzzlepiece.extension.fill=puzzle! speaker.slash=volume-x plus.magnifyingglass=zoom-in
minus.magnifyingglass=zoom-out book=book exclamationmark.shield=shield-alert xmark.shield=shield-x broom=brush-cleaning
person.key=user-round-key textformat.abc=case-sensitive ellipsis.rectangle=rectangle-ellipsis cookie=cookie
clock.arrow.circlepath=history safari=compass checkmark.circle=circle-check paperplane=send character.cursor.ibeam=text-cursor-input
creditcard=credit-card notes=notebook-pen script.ai=scroll-text book.open=book-open book.pin=book-marked house=house
square.2.layers.3d=layers-2 circle.grid.2x3=grip-vertical door=door-open building.2=building-2 person.text.rectangle=id-card
creditcard.2=wallet-cards pencil=pencil square.and.pencil=square-pen sparkles=sparkles stop.fill=square! stop=square
person.crop.circle=circle-user-round text.badge.checkmark=file-check envelope.checkmark=mail-check clock.circle=clock
clock.badge.xmark=clock-alert menu.bars=menu funnel=funnel
arrow.up.from.line=arrow-up-from-line arrow.down.to.line=arrow-down-to-line nosign=ban wand.and.stars=wand-sparkles wifi=wifi
line.3.horizontal.decrease=list-filter square.on.square=copy arrow.triangle.turn.up.right.diamond=signpost
doc.on.clipboard=clipboard-paste app.connected.to.app.below.fill=blocks eyeglasses=glasses star=star star.fill=star!
square.split.2x1=square-split-horizontal clock.badge.checkmark=clock-check split.view=columns-2 doc.zipper=file-archive camera=camera
ruler=ruler arrow.up=arrow-up chevron.right.2=chevrons-right rectangle.portrait.and.arrow.right=log-out square.and.arrow.up=share
arrow.right.to.line=arrow-right-to-line macwindow.badge.plus=square-plus anchor=anchor moon=moon speaker.wave.2=volume-2
text.bubble=speech iphone=smartphone circle.lefthalf=contrast arrow.down.right.and.arrow.up.left=minimize-2 signature=signature
arrow.uturn.left=undo-2
yab.key.pen=key-square yab.globe.pen=globe|badge.pen yab.clock.plus=clock-plus yab.anchor=anchor yab.anchor.slash=link-2-off
yab.archive=archive yab.archive.up=archive-restore yab.archive.down=archive yab.arrowout=arrow-up-right yab.at=at-sign
yab.back=arrow-left yab.bell.slash=bell-off yab.bold=bold yab.book=book yab.bookmark.dl=book-down yab.bookmark.plus=bookmark-plus
yab.bookmark.right=book-up yab.bookmark.search=book-search yab.bookopen=book-open yab.bug=bug yab.calculator=calculator
yab.calendar.check=calendar-check yab.calendar.plus=calendar-plus yab.calendar.question=calendar-search
yab.calendar.right=calendar-arrow-up yab.calendar.x=calendar-x yab.card=credit-card yab.card.dl=credit-card|badge.down
yab.card.plus=credit-card|badge.plus yab.case=case-sensitive yab.case.lower=case-lower yab.case.upper=case-upper yab.chat=message-circle
yab.chat.dot=message-square-dot yab.chat.right=message-square-share yab.chat.spark=message-circle|sparkle.small yab.chat.x=message-circle-x
yab.check=check yab.checklist=list-checks yab.chevdown=chevron-down yab.chevleft=chevron-left yab.chevup=chevron-up
yab.chevupdown=chevrons-up-down yab.clip=paperclip yab.clipboard=clipboard yab.clipboard.right=clipboard-paste
yab.clipboard.x=clipboard-x yab.clock=clock yab.clock.pen=clock|badge.pen yab.clock.right=clock-arrow-up yab.clock.trash=clock-alert
yab.clock.up=clock-arrow-up yab.clock.x=clock|badge.x yab.cmd.plus=command yab.code=code-xml yab.code.spark=file-code yab.cookie=cookie
yab.copy=copy yab.copyframe.at=copy|in.at yab.copyframe.calendar=copy yab.copyframe.card=copy yab.copyframe.code=copy|in.code
yab.copyframe.doc=copy|in.text yab.copyframe.folder=copy yab.copyframe.hash=copy|in.hash yab.copyframe.home=copy yab.copyframe.image=copy
yab.copyframe.key=copy yab.copyframe.link=copy|in.link yab.copyframe.lock=copy yab.copyframe.person=copy|in.person
yab.copyframe.quote=copy|in.text yab.copyframe.smile=copy|in.smile yab.copyframe.text=copy|in.text
yab.doc.check=file-check yab.doc.dl=file-down yab.doc.plus=file-plus yab.doc.right=file-input yab.doc.spark=wand-sparkles
yab.down=arrow-down yab.download=download yab.element=square-dashed yab.element.slash=square-x yab.eye=eye
yab.eye.slash=eye-off yab.folder.open=folder-open yab.folder.closed=folder yab.folder.bolt=folder-cog yab.folder.down=folder-down
yab.folder.minus=folder-minus yab.folder.pause=folder-clock yab.folder.plus=folder-plus yab.folder.refresh=folder-sync
yab.folder.right=folder-input yab.folder.search=folder-search yab.folder.up=folder-up yab.fork=split yab.forward=arrow-right
yab.fwdmail=forward yab.game=gamepad-2 yab.gear=settings yab.globe=globe yab.globe.check=globe-check yab.globe.dl=globe|badge.down
yab.globe.right=globe|badge.right yab.globe.sleep=globe-off yab.globe.trash=globe-x yab.globe.x=globe-x yab.hash=hash
yab.heartchat=message-circle-heart yab.home.plus=house-plus yab.inbox.check=mail-check yab.inbox.left=inbox yab.inbox.plus=mail-plus
yab.inbox.right=inbox yab.iphone=smartphone yab.iphone.right=smartphone yab.italic=italic yab.keyboard=keyboard yab.label=tag
yab.laptop=laptop yab.laptop.right=laptop yab.list=list yab.mail=mail yab.mail.dot=mail|badge.dot yab.mail.minus=mail-minus
yab.mail.plus=mail-plus yab.mail.right=mail|badge.right yab.mail.search=mail-search yab.map=map-pin yab.mic.slash=mic-off
yab.next=skip-forward yab.numlist=list-ordered yab.page=file yab.page.left=file-output yab.page.pen=file-pen
yab.page.search=file-search yab.page.trash=file-x yab.pause=pause yab.pen=pen yab.person.check=user-round-check
yab.person.left=user-round yab.person.minus=user-round-minus yab.person.plus=user-round-plus yab.person.spark=user-round-search
yab.person.x=user-round-x yab.phone=phone yab.pip=picture-in-picture-2 yab.play=play yab.previous=skip-back yab.printer=printer
yab.puzzle.plus=puzzle yab.qrcode=qr-code yab.redo=redo-2 yab.reload=rotate-cw yab.ruler=ruler yab.reload.bolt=rotate-cw
yab.reload.spark=rotate-cw yab.reload.up=rotate-cw yab.reply=reply yab.replyall=reply-all yab.screen=monitor yab.send=send
yab.send.clock=send yab.send.x=send yab.share=share yab.shield.check=shield-check yab.shield.search=shield-question-mark
yab.sidebar=panel-left yab.snap=scissors yab.sleepa=moon-star yab.smile=smile yab.spark=sparkle yab.sparkles.minus=sparkles[0]
yab.sparkles.slash=sparkles[0]|slash yab.speaker=volume-2 yab.speakeroff=volume-x yab.split.plus=square-split-horizontal
yab.split.slash=square|slash yab.star=star yab.star.minus=star-off yab.stop=square yab.suitcase.plus=briefcase yab.window.undo=undo-2
yab.suitcase=briefcase yab.sun=sun yab.tab.down=square-arrow-down yab.tab.left=square-arrow-left yab.tab.plus=square-plus
yab.tab.right=square-arrow-right yab.tab.undo=undo-2 yab.tab.x=square-x yab.tabs=copy yab.tabs.check=copy-check
yab.tabs.down=copy|in.down yab.tabs.out=square-arrow-out-up-right yab.tabs.plus=copy-plus yab.tabs.up=copy|in.up yab.tabs.x=copy-x
yab.terminal=square-terminal yab.text=type yab.text.check=list-check yab.text.minus=list-minus yab.text.plus=list-plus
yab.text.question=file-question-mark yab.text.right=square-arrow-right yab.text.spark=wand-sparkles yab.translate=languages
yab.underline=underline yab.undo=undo-2 yab.up=arrow-up yab.video.dl=file-video yab.audio.dl=file-music yab.video.out=picture-in-picture
yab.video.slash=video-off yab.bar.hide=panel-top-close yab.bar.show=panel-top-open yab.window=app-window-mac
yab.window.out=square-arrow-out-up-right yab.window.plus=square-plus yab.window.right=square-arrow-right yab.x=x yab.zoomin=zoom-in
yab.zoomout=zoom-out
"""

# Names the panels use that Yab left to Apple's symbols; Albor's own, added to the table.
ADDED = """
textformat.size=a-large-small text.quote=text-quote bold=bold italic=italic underline=underline strikethrough=strikethrough
list.number=list-ordered exclamationmark.circle=circle-alert minus.circle.fill=minus.solid watch=watch laptopcomputer=laptop
gauge.with.dots.needle.33percent=gauge xmark.square=square-x rectangle.stack=gallery-vertical-end calendar.badge.plus=calendar-plus
doc.badge.plus=file-plus gamecontroller=gamepad-2 circle.lefthalf.filled=contrast
"""

# Claude's and ChatGPT's marks (Simple Icons, CC0; OpenAI's from 15.0.0, the later ones don't have it), drawn 2 to 22 as Yab's other company marks are.
OPENAI = "M22.2819 9.8211a5.9847 5.9847 0 0 0-.5157-4.9108 6.0462 6.0462 0 0 0-6.5098-2.9A6.0651 6.0651 0 0 0 4.9807 4.1818a5.9847 5.9847 0 0 0-3.9977 2.9 6.0462 6.0462 0 0 0 .7427 7.0966 5.98 5.98 0 0 0 .511 4.9107 6.051 6.051 0 0 0 6.5146 2.9001A5.9847 5.9847 0 0 0 13.2599 24a6.0557 6.0557 0 0 0 5.7718-4.2058 5.9894 5.9894 0 0 0 3.9977-2.9001 6.0557 6.0557 0 0 0-.7475-7.0729zm-9.022 12.6081a4.4755 4.4755 0 0 1-2.8764-1.0408l.1419-.0804 4.7783-2.7582a.7948.7948 0 0 0 .3927-.6813v-6.7369l2.02 1.1686a.071.071 0 0 1 .038.052v5.5826a4.504 4.504 0 0 1-4.4945 4.4944zm-9.6607-4.1254a4.4708 4.4708 0 0 1-.5346-3.0137l.142.0852 4.783 2.7582a.7712.7712 0 0 0 .7806 0l5.8428-3.3685v2.3324a.0804.0804 0 0 1-.0332.0615L9.74 19.9502a4.4992 4.4992 0 0 1-6.1408-1.6464zM2.3408 7.8956a4.485 4.485 0 0 1 2.3655-1.9728V11.6a.7664.7664 0 0 0 .3879.6765l5.8144 3.3543-2.0201 1.1685a.0757.0757 0 0 1-.071 0l-4.8303-2.7865A4.504 4.504 0 0 1 2.3408 7.872zm16.5963 3.8558L13.1038 8.364 15.1192 7.2a.0757.0757 0 0 1 .071 0l4.8303 2.7913a4.4944 4.4944 0 0 1-.6765 8.1042v-5.6772a.79.79 0 0 0-.407-.667zm2.0107-3.0231l-.142-.0852-4.7735-2.7818a.7759.7759 0 0 0-.7854 0L9.409 9.2297V6.8974a.0662.0662 0 0 1 .0284-.0615l4.8303-2.7866a4.4992 4.4992 0 0 1 6.6802 4.66zM8.3065 12.863l-2.02-1.1638a.0804.0804 0 0 1-.038-.0567V6.0742a4.4992 4.4992 0 0 1 7.3757-3.4537l-.142.0805L8.704 5.459a.7948.7948 0 0 0-.3927.6813zm1.0976-2.3654l2.602-1.4998 2.6069 1.4998v2.9994l-2.5974 1.4997-2.6067-1.4997Z"
CLAUDE = "m4.7144 15.9555 4.7174-2.6471.079-.2307-.079-.1275h-.2307l-.7893-.0486-2.6956-.0729-2.3375-.0971-2.2646-.1214-.5707-.1215-.5343-.7042.0546-.3522.4797-.3218.686.0608 1.5179.1032 2.2767.1578 1.6514.0972 2.4468.255h.3886l.0546-.1579-.1336-.0971-.1032-.0972L6.973 9.8356l-2.55-1.6879-1.3356-.9714-.7225-.4918-.3643-.4614-.1578-1.0078.6557-.7225.8803.0607.2246.0607.8925.686 1.9064 1.4754 2.4893 1.8336.3643.3035.1457-.1032.0182-.0728-.164-.2733-1.3539-2.4467-1.445-2.4893-.6435-1.032-.17-.6194c-.0607-.255-.1032-.4674-.1032-.7285L6.287.1335 6.6997 0l.9957.1336.419.3642.6192 1.4147 1.0018 2.2282 1.5543 3.0296.4553.8985.2429.8318.091.255h.1579v-.1457l.1275-1.706.2368-2.0947.2307-2.6957.0789-.7589.3764-.9107.7468-.4918.5828.2793.4797.686-.0668.4433-.2853 1.8517-.5586 2.9021-.3643 1.9429h.2125l.2429-.2429.9835-1.3053 1.6514-2.0643.7286-.8196.85-.9046.5464-.4311h1.0321l.759 1.1293-.34 1.1657-1.0625 1.3478-.8804 1.1414-1.2628 1.7-.7893 1.36.0729.1093.1882-.0183 2.8535-.607 1.5421-.2794 1.8396-.3157.8318.3886.091.3946-.3278.8075-1.967.4857-2.3072.4614-3.4364.8136-.0425.0304.0486.0607 1.5482.1457.6618.0364h1.621l3.0175.2247.7892.522.4736.6376-.079.4857-1.2142.6193-1.6393-.3886-3.825-.9107-1.3113-.3279h-.1822v.1093l1.0929 1.0686 2.0035 1.8092 2.5075 2.3314.1275.5768-.3218.4554-.34-.0486-2.2039-1.6575-.85-.7468-1.9246-1.621h-.1275v.17l.4432.6496 2.3436 3.5214.1214 1.0807-.17.3521-.6071.2125-.6679-.1214-1.3721-1.9246L14.38 17.959l-1.1414-1.9428-.1397.079-.674 7.2552-.3156.3703-.7286.2793-.6071-.4614-.3218-.7468.3218-1.4753.3886-1.9246.3157-1.53.2853-1.9004.17-.6314-.0121-.0425-.1397.0182-1.4328 1.9672-2.1796 2.9446-1.7243 1.8456-.4128.164-.7164-.3704.0667-.6618.4008-.5889 2.386-3.0357 1.4389-1.882.929-1.0868-.0062-.1579h-.0546l-6.3385 4.1164-1.1293.1457-.4857-.4554.0608-.7467.2307-.2429 1.9064-1.3114Z"

# Lucide's hand, filled: its four fingers parted, one outline from the top going left, as the agent's face turns into it.
HAND = "M11.86 2.24L11.39 2.31L11.11 2.43L10.86 2.6L10.65 2.81L10.48 3.06L10.32 3.5L10.29 3.81L10.29 12L9.05 12L9.05 5.72L9.02 5.4L8.93 5.1L8.78 4.84L8.59 4.61L8.36 4.41L8.09 4.27L7.8 4.18L7.48 4.14L7.01 4.22L6.6 4.41L6.27 4.72L6.03 5.1L5.92 5.56L5.91 12.68L5.73 12.53L5.34 12.3L5.13 12.21L4.71 12.1L4.28 12.07L3.85 12.12L3.43 12.25L3.23 12.34L2.86 12.59L2.69 12.75L2.53 12.92L2.28 13.29L2.18 13.49L2.05 13.91L2 14.34L2.03 14.77L2.14 15.19L2.22 15.4L2.46 15.78L2.6 15.96L6.35 19.7L7.3 20.45L7.97 20.86L8.68 21.19L9.43 21.44L9.83 21.54L10.67 21.68L12.05 21.76L13.95 21.76L14.78 21.72L15.58 21.6L16.35 21.4L17.09 21.13L17.79 20.79L18.45 20.39L19.07 19.92L19.64 19.4L20.16 18.83L20.63 18.21L21.03 17.55L21.37 16.85L21.64 16.11L21.84 15.34L21.96 14.54L22 13.71L21.99 7.85L21.88 7.43L21.66 7.06L21.35 6.78L20.96 6.59L20.52 6.53L20.23 6.56L19.82 6.7L19.48 6.96L19.3 7.18L19.16 7.43L19.06 7.85L19.05 12L17.81 12L17.81 5.53L17.74 5.06L17.62 4.78L17.45 4.53L17.12 4.22L16.85 4.08L16.56 3.99L16.24 3.95L15.92 3.99L15.49 4.14L15.24 4.31L14.94 4.65L14.74 5.06L14.68 5.36L14.67 12L13.43 12L13.42 3.65L13.31 3.2L13.16 2.93L12.97 2.7L12.74 2.51L12.47 2.36L12.02 2.25Z"

BADGE = lambda d: f'<path d="{d}"/>'   # in the lower right corner; what is under it is cut away
OWN = {
    "x.solid": f'<path {SOLID} d="M12 2a10 10 0 1 0 0 20 10 10 0 0 0 0-20z{X}"/>',
    "triangle.solid": f'<path {SOLID} d="M10.27 3a2 2 0 0 1 3.46 0l8.27 15a2 2 0 0 1-1.73 3H3.73A2 2 0 0 1 2 18zM11 8.5v5h2v-5zM11 16v2h2v-2z"/>',
    "mail.solid": f'<path {SOLID} d="M4 4h16a2 2 0 0 1 2 2v.4l-10 6.4L2 6.400V6a2 2 0 0 1 2-2zM2 8.800l9.460 6.040a1 1 0 0 0 1.080 0L22 8.800V18a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2z"/>',
    "doc.solid": f'<path {SOLID} d="M6 2h9l5 5v13a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2zM8 11.500v2h8v-2zM8 15.500v2h8v-2z"/>',
    "key.solid": f'<path {SOLID} d="M15.500 2a6.500 6.500 0 0 0-6.200 8.460L2 17.760V22h5v-2.500h2.500V17H12l1.540-1.540A6.500 6.500 0 1 0 15.500 2zM17 5.500a1.500 1.500 0 1 1 0 3 1.500 1.500 0 0 1 0-3z"/>',
    "speaker.solid": '<path fill="#000" d="M11 4.702a.705.705 0 0 0-1.203-.498L6.413 7.587A1.400 1.400 0 0 1 5.416 8H3a1 1 0 0 0-1 1v6a1 1 0 0 0 1 1h2.416a1.400 1.400 0 0 1 .997.413l3.383 3.384A.705.705 0 0 0 11 19.298z"/>',
    "claude": f'<path transform="translate(2 2) scale(0.8333)" stroke-width="0" fill="#000" d="{CLAUDE}"/>',
    "openai": f'<path transform="translate(2 2) scale(0.8333)" stroke-width="0" fill="#000" d="{OPENAI}"/>',
    "hand.solid": f'<path stroke-width="0" fill="#000" d="{HAND}"/>',
    "ghost.solid": f'<path {SOLID} d="M12 1a9 9 0 0 0-9 9v12a1 1 0 0 0 1.700.7L7 20.400l1.800 1.800a1 1 0 0 0 1.400 0L12 20.400l1.800 1.800a1 1 0 0 0 1.400 0L17 20.400l2.300 2.300A1 1 0 0 0 21 22V10a9 9 0 0 0-9-9zM9 8.500a1.500 1.500 0 1 1 0 3 1.500 1.500 0 0 1 0-3zM15 8.500a1.500 1.500 0 1 1 0 3 1.500 1.500 0 0 1 0-3z"/>',
    "terminal.solid": f'<path {SOLID} d="M5 2h14a3 3 0 0 1 3 3v14a3 3 0 0 1-3 3H5a3 3 0 0 1-3-3V5a3 3 0 0 1 3-3zM6.300 7.700 8.600 10l-2.300 2.300 1.400 1.400L11.400 10 7.700 6.300zM12 12v2h5v-2z"/>',
    "check.solid": f'<path {SOLID} d="M5 2h14a3 3 0 0 1 3 3v14a3 3 0 0 1-3 3H5a3 3 0 0 1-3-3V5a3 3 0 0 1 3-3zM7.300 12.700l3.200 3.200 6.200-6.200-1.400-1.400-4.800 4.800-1.800-1.800z"/>',
    "minus.solid": f'<path {SOLID} d="M12 2a10 10 0 1 0 0 20 10 10 0 0 0 0-20zM7.500 11h9v2h-9z"/>',
    "mark.alert": '<path d="M12 4v10M12 19h.01"/>',
    "fifteen": '<path d="M8.500 10.500 10 9.500v5.500M15.500 9.500H13v2.250h.9a1.600 1.600 0 0 1 0 3.250H12.800"/>',
    "slash": '<path d="M3 3l18 18"/>',
    "sparkle.small": '<path d="M12 8.500c.4 2.200 1.300 3.100 3.500 3.500-2.200.4-3.100 1.300-3.500 3.500-.4-2.200-1.300-3.100-3.500-3.500 2.200-.4 3.100-1.300 3.500-3.500z"/>',
    "in.text": '<path d="M12 13h6M12 17h4"/>', "in.hash": '<path d="M12 13.500h6M12 16.500h6M14 12v6M16.500 12v6"/>',
    "in.at": '<circle cx="15" cy="15" r="2.500"/>', "in.code": '<path d="m13.500 13-2 2 2 2M16.500 13l2 2-2 2"/>',
    "in.link": '<path d="M12.500 17.500l5-5M14 12.500h3.500V16"/>', "in.person": '<circle cx="15" cy="13.500" r="1.500"/><path d="M12 18.500a3 3 0 0 1 6 0"/>',
    "in.smile": '<path d="M13 13h.01M17 13h.01M12.500 16a3 3 0 0 0 5 0"/>',
    "in.down": '<path d="M15 12v6M12.500 15.500 15 18l2.500-2.500"/>', "in.up": '<path d="M15 18v-6M12.500 14.500 15 12l2.500 2.500"/>',
    "badge.plus": BADGE("M18.500 15.500v6M15.500 18.500h6"), "badge.down": BADGE("M18.500 15v6.500M15.500 18.500l3 3 3-3"),
    "badge.right": BADGE("M15 18.500h6.500M18.500 15.500l3 3-3 3"), "badge.x": BADGE("M16 16l5 5M21 16l-5 5"),
    "badge.pen": BADGE("M15 21.500l.6-2.300 4-4a1.200 1.200 0 0 1 1.700 1.700l-4 4z"), "badge.dot": '<circle cx="19" cy="6" r="3" fill="#000" stroke-width="0"/>',
}

MARKS = """
home=house suitcase-work=briefcase book=book folder=folder star=star heart=heart bell=bell calendar=calendar email=mail playlist=list-music
headphones=headphones camera=camera images=images globe=globe airplane=plane map=map compass-round=compass shopping-bag=shopping-bag
store=store card=credit-card wallet=wallet bank=landmark receipt-bill=receipt-text calculator=calculator chart=chart-column code=code-xml
console=square-terminal bug=bug robot=bot brain=brain sparkle=sparkle lightning=zap rocket=rocket fire=flame moon=moon sun=sun cloud=cloud
tree=tree-deciduous flower-shape=flower cat=cat pizza=pizza fork-knife=utensils cup-hot=coffee gamecontroller=gamepad-2 trophy=trophy
medal=medal basketball=volleyball bike=bike school=graduation-cap lab=flask-conical atom=atom newspaper=newspaper note=sticky-note
clipboard=clipboard archive=archive package=package tag=tag bookmark=bookmark flag=flag key=key-round lock=lock shield=shield user=user-round
people=users-round buildings=building-2 settings-gear=settings color-palette=palette brush=paintbrush pencil=pencil ruler=ruler anchor=anchor
door=door-open ticket=ticket crown=crown diamond=gem target=target pin=pin location=map-pin phone=smartphone video=video microphone=mic
macbook=laptop keyboard=keyboard chat-bubbles=messages-square inbox-empty=inbox gift=gift bed=bed sofa=sofa truck=truck car=car
emoji.smileys=smile emoji.nature=sun emoji.food=coffee emoji.activity=volleyball emoji.travel=car emoji.objects=gift emoji.symbols=heart
emoji.flags=flag restore=rotate-ccw
"""

SPACES = """
star.fill=star! bookmark.fill=bookmark! heart.fill=heart! asterisk=asterisk bell.fill=bell! lightbulb.fill=lightbulb!
square.on.circle.fill=shapes! square.grid.2x2.fill=layout-grid! circle.grid.3x3.fill=grip square.3.layers.3d=layers! cylinder.fill=server
rectangle.stack.fill=gallery-vertical-end! folder.fill=folder! envelope.fill=mail.solid checkmark.square.fill=check.solid
apple.terminal.fill=terminal.solid square.fill=square! moon.fill=moon! globe.americas.fill=orbit pawprint.fill=paw-print!
basket.fill=shopping-basket gift.fill=gift fork.knife=utensils dumbbell.fill=dumbbell airplane=plane! bandage.fill=bandage
chevron.left.forwardslash.chevron.right=code-xml cloud=cloud! theatermasks.fill=ghost.solid scroll.fill=receipt-text hand.thumbsup.fill=thumbs-up!
"""

TIDY = {"stick": "brush-cleaning", "bigSpark": "=M5.500 2c.4 2 1.200 2.800 3.200 3.200-2 .4-2.800 1.200-3.200 3.200-.4-2-1.200-2.800-3.200-3.200 2-.4 2.800-1.200 3.200-3.200z",
        "smallSpark": "=M19 3.500c.2 1.200.7 1.700 1.900 1.900-1.200.2-1.700.7-1.900 1.900-.2-1.200-.7-1.700-1.900-1.900 1.200-.2 1.700-.7 1.900-1.900z"}

# Not Central's: Yab's own face and marks, and Simple Icons' marks (CC0).
KEPT = {"agent.face", "brand.cursor", "brand.gemini", "brand.blobplus", "brand.charm", "yab.threads"}

ROOT = 'xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"'


def table(text):
    out = {}
    for pair in text.split():
        name, _, art = pair.partition("=")
        assert name not in out, name
        out[name] = art
    return out


def names(art):
    return [re.match(r"[^!\[]+", part)[0] for part in art.split("|")]


def load(folder):
    """Reads the shapes named here out of lucide-react's modules."""
    wanted = set()
    for art in [*table(GLYPHS).values(), *table(ADDED).values(), *table(MARKS).values(), *table(SPACES).values(), "brush-cleaning"]:
        wanted |= {n for n in names(art) if n not in OWN}
    out = {}
    for name in sorted(wanted):
        path = os.path.join(folder, name + ".mjs")
        text = open(path).read()
        alias = re.search(r"export \{[^}]*default \} from '\./([\w-]+)\.mjs'", text)
        if "__iconNode = " not in text and alias:
            text = open(os.path.join(folder, alias[1] + ".mjs")).read()
        body = text[text.index("__iconNode = ") + 13:text.index("];\nconst") + 1]
        body = re.sub(r'([{,]\s*)(\w+):', r'\1"\2":', body)
        node = json.loads(re.sub(r",(\s*[\]}])", r"\1", body))
        out[name] = [[tag, {k: v for k, v in at.items() if k != "key"}] for tag, at in node]
    return out


def element(tag, at, fill):
    at = dict(at)
    if fill: at["fill"] = "#000"
    elif at.get("fill") == "currentColor": at["fill"] = "#000"
    return f"<{tag} " + " ".join(f'{k}="{v}"' for k, v in at.items()) + "/>"


def draw(art, lucide):
    if art.startswith("="): return f'<path d="{art[1:]}"/>'
    parts, badge = [], any(p.startswith("badge.") and p != "badge.dot" for p in art.split("|"))
    for part in art.split("|"):
        name, pick, fill = re.fullmatch(r"([^!\[]+)(?:\[([\d,]+)\])?(!?)", part).groups()
        if name in OWN: parts.append(OWN[name]); continue
        node = lucide[name]
        if pick: node = [node[int(i)] for i in pick.split(",")]
        shape = "".join(element(t, a, fill) for t, a in node)
        if badge: shape = f'<g clip-path="url(#c)">{shape}</g>'
        parts.append(shape)
    cut = '<defs><clipPath id="c"><path d="M0 0h24v13H13v11H0z"/></clipPath></defs>' if badge else ""
    return cut + "".join(parts)


def main():
    args = sys.argv[1:]
    root = args[args.index("--root") + 1] if "--root" in args else os.path.abspath(os.path.join(HERE, "..", "..", ".."))
    store = os.path.join(HERE, "lucide.json")
    if "--lucide" in args:
        json.dump(load(args[args.index("--lucide") + 1]), open(store, "w"), separators=(",", ":"), sort_keys=True)
    lucide = json.load(open(store))
    fast = os.path.join(root, "vendor/YabOriginal/Sources/Fast/")

    def rewrite(path, edit):
        old = open(path).read()
        new = edit(old)
        if new != old:
            with open(path + ".new", "w") as f: f.write(new)
            os.replace(path + ".new", path)
        print(os.path.relpath(path, root), "changed" if new != old else "same")

    glyphs, added = table(GLYPHS + "brand.claude=claude brand.openai=openai"), table(ADDED)
    assert not set(glyphs) & set(added)
    def edit_glyphs(text):
        left = set(glyphs); stay = []
        def one(m):
            if m[1] in added: return ""
            if m[1] not in glyphs:
                stay.append(m[1]); return m[0]
            left.discard(m[1])
            return f'        "{m[1]}": ##"<svg {ROOT}>{draw(glyphs[m[1]], lucide)}</svg>"##,'
        text = re.sub(r'^        "([^"]+)": ##".*?"##,$', one, text, flags=re.M)
        assert not left, left
        text = re.sub(r"\n\n(?=        \")", "\n", re.sub(r"\n{3,}", "\n\n", text))
        unknown = set(stay) - KEPT
        if unknown: print("  NOT REPLACED:", sorted(unknown))
        # The notes in the table name Central's drawings; they are gone.
        start = text.index("svgs: [String: String] = [")
        head, body = text[:start], text[start:]
        end = body.index("\n    ]\n")
        end = len(body[:end].rstrip())
        extra = "".join(f'\n        "{n}": ##"<svg {ROOT}>{draw(a, lucide)}</svg>"##,' for n, a in added.items())
        table_ = "\n".join(l for l in body[:end].split("\n") if not l.startswith("        //"))
        head = re.sub(r"// They come from Central Icon System.*?// \"\.fill\"\. Each", "// Albor: drawn from Lucide (ISC), not Yab's own Central Icon System, whose licence doesn't allow use outside\n// Yab. scripts/albor/icons/gen_yab.py writes the table below. Each", head, flags=re.S)
        return head + table_ + extra + "\n    ]\n" + body[body.index("\n    ]\n") + 7:]
    for package in ("YabOriginal", "YabAIPanel"):
        rewrite(os.path.join(root, f"vendor/{package}/Sources/YabDesign/Glyphs.swift"), edit_glyphs)

    marks = table(MARKS)
    def edit_marks(text):
        seen = set()
        def one(m):
            seen.add(m[1])
            return f'        "{m[1]}": ##"<g stroke="#000" stroke-width="2">{draw(marks[m[1]], lucide)}</g>"##,'
        text = re.sub(r'^        "([^"]+)": ##".*?"##,$', one, text, flags=re.M)
        assert seen == set(marks), seen ^ set(marks)
        return re.sub(r"Central Icon System, style\n// round-outlined-radius-2-stroke-2, the paths exact, as Glyphs\.swift has\n// them: each",
                      "Albor: drawn from Lucide (ISC)\n// by scripts/albor/icons/gen_yab.py, as Glyphs.swift's are: each", text)
    rewrite(fast + "IconMarks.swift", edit_marks)

    spaces = table(SPACES)
    def edit_spaces(text):
        seen = set()
        def one(m):
            seen.add(m[2])
            art = spaces[m[2]]
            return f'{m[1]}source: "lucide:{names(art)[0]}"{m[3]}##"<svg {ROOT}>{draw(art, lucide)}</svg>"##'
        text = re.sub(r'(^        "([^"]+)": Entry\([^\n]*?)source: "(?:central|lucide):[^"]*"([^\n]*?svg: )##".*?"##', one, text, flags=re.M)
        assert seen == set(spaces), seen ^ set(spaces)
        return text.replace("31 Central\n/// drawings", "31 Lucide\n/// drawings (Albor: Yab's were Central's)")
    rewrite(fast + "SpaceIconArt.swift", edit_spaces)

    def edit_tidy(text):
        for name, art in TIDY.items():
            new = f'static let {name} = art(##"<g stroke="#000" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">{draw(art, lucide)}</g>"##)'
            text, n = re.subn(rf'static let {name} = art\(##".*?"##\)', lambda _: new, text)
            assert n == 1, name
        # Each spark grows from its own middle.
        return (text.replace("UnitPoint(x: 10.5 / 24, y: 4.5 / 24)", "UnitPoint(x: 5.5 / 24, y: 5.2 / 24)")
                    .replace("UnitPoint(x: 5.5 / 24, y: 8.5 / 24)", "UnitPoint(x: 19 / 24, y: 5.4 / 24)"))
    rewrite(fast + "Tidy.swift", edit_tidy)

    def edit_hand(start):
        def edit(text):
            text, n = re.subn(rf'({re.escape(start)})[^"\']*', lambda m: m[1] + HAND, text)
            assert n == 1, start
            return text
        return edit
    for package in ("YabOriginal", "YabAIPanel"):
        rewrite(os.path.join(root, f"vendor/{package}/Sources/Fast/AgentFace.swift"), edit_hand('handPath = "'))
    rewrite(os.path.join(root, "vendor/YabOriginal/AlborResources/PageScripts/site-items.js"), edit_hand("var HAND = '"))


if __name__ == "__main__":
    main()
