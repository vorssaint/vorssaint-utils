## [3.4.7] - 2026-12-21

### Podsumowanie
Możesz wybrać aplikacje z podglądem okien w Docku, wklejać tekst bez formatowania z historii schowka i kopiować ostatnie zrzuty ekranu. Notatnik zapamiętuje miejsce w każdej notatce. Eksport nagrań jest szybszy. Dodano też języki kataloński, czeski i niderlandzki.

### Dodano
- W ustawieniach podglądu Docka wybierz, czy pokazywać podgląd okien tylko dla aplikacji z listy, czy dla wszystkich poza nimi. Podziękowania dla @ywu73 i @pengpoom.
- W historii schowka wybierz przy tekście „Wklej jako zwykły tekst”, aby usunąć formatowanie i zachować poprzednią zawartość schowka. Podziękowania dla @iva-zhu i @jphughan1.
- Zrzut ekranu można skopiować bezpośrednio z listy ostatnich zrzutów. Jeśli plik zmieni się w trakcie kopiowania, Vorssaint przerwie operację. Podziękowania dla @JoSsArNaUd.
- Kliknij odliczanie, aby anulować zrzut ekranu lub nagrywanie przed rozpoczęciem. Podziękowania dla @ismailnakkar.
- Nowa opcja szybkiego eksportu w edytorze nagrań zapisuje wideo w pełnej rozdzielczości z szybkością do 30 kl./s.
- Po skopiowaniu tekstu z ekranu można wyłączyć wyskakujące potwierdzenie. Komunikaty o kodach QR i braku wyników nadal się pojawiają. Podziękowania dla @ywu73 i @EliezerDimbert.
- Do czasu zamknięcia aplikacji Notatnik na Dynamic Island pamięta zaznaczenie i pozycję przewijania każdej notatki, również przy ponownym otwarciu wyniku wyszukiwania. Podziękowania dla @domverity.
- Kliknij dwukrotnie plik na Półce, aby go otworzyć. Podziękowania dla @iva-zhu i @Bald-M.
- Vorssaint jest teraz dostępny po katalońsku, czesku i niderlandzku. Podziękowania dla @rgrvlsk, @alarno, @Ales1719 i @createthisnl.

### Zmiany
- Kliknięcie odczytu na wspólnym wskaźniku paska menu otwiera panel nawet przy ukrytej ikonie aplikacji. Jeśli wolisz otwierać szczegóły odczytu, włącz tę opcję w ustawieniach Monitora. Podziękowania dla @Memphizzz, @Valexander7 i @meng-zui.
- Wskaźniki na pasku menu pomijają odświeżanie, gdy wartości i układ pozostają bez zmian. Podziękowania dla @Stooovie i @T-Tonic.
- Przełącznik aplikacji rzadziej odpytuje usługi dostępności o procesy pomocnicze w tle i rzadziej sprawdza szybko zmieniające się tytuły okien. Podziękowania dla @jJup0 i @signingoff-dubey.
- Ponowne otwarcie podglądu długiej notatki bez zmian mniej obciąża procesor.
- Powyżej 100% mikser mocniej wzmacnia dźwięk cichych aplikacji. Zapisana głośność pozostaje taka sama, więc po aktualizacji suwak może wskazywać niższą wartość. Podziękowania dla @Mahmutakin99 i @humantolik.
- Po zmianie głośności aplikacji mikser mniej obciąża procesor podczas odtwarzania. Podziękowania dla @yunusornek.
- Nowa nazwa blokady aplikacji Muzyka wyjaśnia, że dotyczy klawiszy multimedialnych. Opis tłumaczy, dlaczego słuchawki bezprzewodowe mogą nadal otwierać Muzykę. Podziękowania dla @Golubb, @messiosd-lang i @milchi03.
- Na obsługiwanych Macach tryby zrównoważony i małego pliku przyspieszają eksport. Menu jakości wyjaśnia, kiedy to działa i jak tryb małego pliku zmniejsza rozdzielczość.
- W macOS 27.3 panel uprawnień wskazuje, kiedy Vorssaint może sterować tylko wybranymi aplikacjami, i podpowiada, gdzie zarządzać dostępem do aplikacji i folderów.
- Prośby o dostęp do mikrofonu i dźwięku systemowego oraz przewodnik po uprawnieniach omawiają teraz nagrywanie samego dźwięku, transmisje i udostępnianie.
- Narzędzie do czyszczenia domyślnie pomija pliki obsługi urządzeń i nie usuwa automatycznie danych kompilacji, gdy Xcode jest otwarty. Podziękowania dla @signingoff-dubey.
- Jeśli otworzysz panel czyszczenia podczas zaplanowanego skanowania i pozostaniesz w nim, możesz przejrzeć wyniki przed usunięciem plików.
- Agenci AI szacują koszty według nowych cen, także dla GPT-6.3 Astra i GPT-6 Cyber. Nowe stawki GPT-5.6 Sol dotyczą również wcześniejszego użycia.

### Poprawki
- Klawiatura i mysz działają także wtedy, gdy Vorssaint jest zajęty, również po wybudzeniu ekranu. Rejestrator skrótów i zielony przycisk okna po przerwie pomijają niedokończone gesty. Podziękowania dla @GeezusChrotch i @nxbeeeel.
- Zapis ustawień w tle nie zawiesza już aplikacji, także przy jej zamykaniu z włączonym klawiszem Super. Podziękowania dla @the1pratik.
- Tryb czyszczenia utrzymuje blokadę klawiatury, nawet gdy aplikacja jest zajęta. Aby odblokować klawiaturę, pięć razy naciśnij Escape.
- Klawisz Super zachowuje pozostałe przypisania na każdej klawiaturze, sprawdza je po wybudzeniu lub ponownym podłączeniu i przywraca pierwotne działanie klawisza po wyłączeniu. Podziękowania dla @Helloworld862, @azharpratama, @Polovinkin, @andreasmartin i @LechTheMitch.
- Boczne przyciski myszy Wstecz i Dalej działają w oknach otwierania i zapisywania plików. Przed wysłaniem polecenia nawigacja myszą sprawdza aktywne okno. Podziękowania dla @abhinandmv i @devHamid93.
- Aplikacje wyłączone z obsługi przewijania otrzymują oryginalny ruch kółka nawet wtedy, gdy macOS nie rozpoznaje okna pod wskaźnikiem. Podziękowania dla @Valexander7 i @moedwyn.
- Przy aktywacji okien wskaźnikiem zamknięte okno pozostaje zamknięte, nawet gdy wskaźnik jest nad nim. Podziękowania dla @Okungurov.
- Po kliknięciu biurka wskaźnik może ponownie aktywować okna Findera. W macOS 27 można też kierować do okna wpisywany tekst bez wysuwania okna na pierwszy plan. Podziękowania dla @Mujtaba1i, @jgallinari i @mujtaba1i1.
- Kończenie pracy po zamknięciu okna znów działa w macOS 14 i 15, także w aplikacjach z ukrytym oknem. Aplikacja pozostaje otwarta, jeśli okno jest zminimalizowane lub nie uda się sprawdzić jego stanu. Podziękowania dla @marcfusch, @wangsub0424-del, @yahav2305, @Renginiuveidrodis i @Xander-AJ.
- Panel paska menu, ustawienia i rozwijane listy otwierają się w bieżącej przestrzeni, także nad aplikacją pełnoekranową. Podziękowania dla @jng011.
- Kliknięcie poza panelem paska menu zamyka go również na karcie szybkich przełączników. Podziękowania dla @signingoff-dubey.
- Lista funkcji zachowuje pozycję przewijania przy szybkich zmianach komunikatów o ponownym uruchomieniu lub nieużywanych funkcjach. Podziękowania dla @COMEBACKISREAL.
- Po kliknięciu aplikacji w Docku na początek przełącznika trafia tylko aktywowane okno. Podziękowania dla @iva-zhu i @Roconx.
- Przełącznik znajduje więcej okien na innych biurkach bez przechodzenia między przestrzeniami, także okna prywatne Safari otwarte pod koniec długiej sesji. Podziękowania dla @JustinFB.
- Okno projektu Premiere Pro pojawia się w przełączniku. Działają w nim skróty układu okien i zielony przycisk. Podziękowania dla @Flittis i @raulpop8.
- Podgląd Docka, przełącznik aplikacji i pasek poleceń ignorują znak wodny Feishu i Lark również na innym biurku i w trybie pełnoekranowym. Podziękowania dla @guoyida.
- Podgląd Docka pozostaje otwarty podczas korzystania z menu kontekstowego okna. Podziękowania dla @ywu73 i @thelittlecodingpenguin.
- Podczas przeciągania pliku Dynamic Island pokazuje miejsce upuszczenia na Półce również na pełnym ekranie i po otwarciu Mission Control u góry ekranu. Nadal działa skrót ⌘Tab. Podziękowania dla @Valexander7 i @yusrmuttaqien.
- W macOS 27 kliknięcie, przesunięcie palcem i najechanie wskaźnikiem znów otwierają Dynamic Island, także gdy mieści się w wycięciu kamery lub element paska menu nachodzi na wycięcie. Podziękowania dla @signingoff-dubey, @Acfufu, @vibedemos-subasi i @GorangN.
- Nieaktywna Dynamic Island ustępuje miejsca tylko elementowi paska menu pod wskaźnikiem. Po zakończeniu przeciągania poza wyspę pojawia się ponownie, nawet jeśli wskaźnik się nie porusza. Podziękowania dla @ABHutton i @dusts916.
- W macOS 27 Dynamic Island w kształcie wycięcia znów zamyka się z animacją, gdy nie ma aktywności do pokazania. Podziękowania dla @baniatoren, @Valexander7 i @suhrudsh.
- Na Dynamic Island podświetlenie pod wskaźnikiem jest wyśrodkowane względem ikony i podpisu każdego elementu. Podziękowania dla @nimakarimi97 i @Walruspingpong.
- Gdy obok kamery brakuje miejsca, Dynamic Island pokazuje odliczanie tuż przy tytule wydarzenia i zajmuje mniej miejsca pod kamerą. Podziękowania dla @hoony6134.
- Tekst utworu w Spotify pozostaje widoczny, gdy płynne przejście skraca utwór tuż po rozpoczęciu odtwarzania. Podziękowania dla @imuhammadnadeem i @tuiiis.
- Notatnik cofa zmiany i zaznacza zadania we właściwej notatce, nawet jeśli dwie mają identyczną treść. Edycja tekstu ze znakami diakrytycznymi nie przesuwa zaznaczenia na inne zadanie.
- Przesunięcie suwaka przez 100% nie przerywa już dźwięku, gdy podłączony jest tylko bezczynny proces pomocniczy. Jeśli mikser odbierał wyłącznie ciszę, przy 100% domyślne wyjście przejmuje macOS. Podziękowania dla @Ibra-U i @jdanieluribe1-hub.
- Podczas zmiany wyjścia można wyciszyć lub ściszyć aplikację. Jeśli zmiana się nie powiedzie, poprzednie wyjście nie zostanie pogłośnione.
- Mikser na Dynamic Island wyświetla pełną wartość powyżej 100%. Ikona głośnika odzwierciedla głośność i zmienia kolor na pomarańczowy po wzmocnieniu. Podziękowania dla @stieludv.
- Przy włączonym wskaźniku Dynamic Island klawisze głośności przywracają na wyjściach Maca poziom sprzed wyciszenia. Głośniki monitora sterowane bezpośrednio nadal zaczynają od zera. Podziękowania dla @chanmuzi i @mirctn.
- Na wyjściach USB, Bluetooth i wirtualnych pojawia się tylko jeden wskaźnik głośności. Gdy klawisze obsługuje macOS, jego wskaźnik zastępuje wskaźnik Dynamic Island. Podziękowania dla @yunusornek, @Moha009, @Johann-Goncalves-Pereira i @ypetrov-lang.
- Po chwilowej utracie wejścia audio można ponownie włączyć mikrofon bez restartu. Podziękowania dla @godorowski.
- Gdy obowiązuje reguła zasilania, odłączenie Maca od prądu kończy bezterminową blokadę usypiania po ustawionym czasie, także po restarcie. Pozostałe aktywne reguły nadal obowiązują. Podziękowania dla @yunusornek, @sjcorp, @Xander-AJ i @Nikhil-Nagendra.
- Jeśli macOS odmawia włączenia monitora, Vorssaint ponawia próbę po wybudzeniu lub otwarciu pokrywy. Jeśli nie rozpozna monitora, kliknij ponownie, aby go włączyć. Podziękowania dla @araba-u i @Revita1ize.
- Po ponownym podłączeniu monitora z nowym identyfikatorem panel ekranów pamięta jasność do końca sesji, o ile monitor ma unikatowy numer seryjny. Podziękowania dla @Valexander7 i @Joshua-JES-AI.
- Jeśli po wybudzeniu monitor na chwilę przestaje odpowiadać, panel ekranów ponownie sprawdza jasność, nawet przy wyłączonym sterowaniu głośnikami. Podziękowania dla @maheshsaiganesh.
- Po powrocie do panelu ekranów lub najechaniu na suwak głośności widać zmiany wprowadzone na samym monitorze. Podziękowania dla @nailfaker.
- Kliknięcie w dowolnym miejscu wiersza „Więcej opcji” w ustawieniach zrzutów ekranu lub ekranów rozwija albo zwija tę sekcję. Podziękowania dla @Bald-M i @nailfaker.
- Gdy brakuje miejsca, Dynamic Island używa krótszych podpisów, aby odróżnić przewijane zrzuty od zwykłych. Mieszczą się też długie nazwy mikrofonów i podpisy nagrywania.
- Vorssaint przechowuje tymczasowe kopie zrzutów w prywatnym folderze. Podczas czyszczenia rozpoznaje kopie ze starszych wersji i pomija nieznane pliki.
- Długie nieruchome sceny nie obniżają już liczby klatek w nowych nagraniach eksportowanych z szybkością 30 lub 60 kl./s.
- Rejestrator ekranu zachowuje ostatnią nieruchomą scenę do końca nagrania, nawet gdy koder ma chwilowe opóźnienie.
- Błędna informacja macOS o braku miejsca na dysku kopii tymczasowych nie przerywa nagrywania ani nie blokuje importu filmów i obrazów.
- Jeśli zaraz po zatrzymaniu nagrania spróbujesz zamknąć aplikację lub zaimportować ustawienia, Vorssaint zaczeka na zakończenie zapisu. Jeśli zapis utknie, po 20 sekundach możesz ponowić próbę zamknięcia.
- Czas od wykonania zrzutu lub ostatniego sprawdzenia aktualizacji aplikacji jest podawany w języku programu.
- Tworzenie pliku w Finderze działa na udziałach sieciowych i dyskach zewnętrznych, także zamontowanych w trakcie uruchamiania rozszerzenia lub później. Podziękowania dla @nimakarimi97 i @tgo-dl.
- Ikony menu tworzenia pliku w Finderze są czytelniejsze w trybie ciemnym. Podziękowania dla @hexwarrior6 i @mrallanklein.
- Wycinanie i wklejanie w Finderze uwzględnia aktywny układ klawiatury. Skróty ⌘X, ⌘C i ⌘V działają też w układzie Dvoraka. Podziękowania dla @mbastakis i @Nikhil-Nagendra.
- Przy wklejaniu obrazu jako pliku w Finderze Vorssaint pomija opóźnione ⌘V, jeśli zmienisz aplikację, skopiujesz coś innego lub sprawdzanie zajmie ponad sekundę.
- Wielowierszowe fragmenty tekstu, pasek poleceń i historia schowka poprawnie wklejają tekst w układach z innym położeniem klawisza V, w tym Dvoraka i tureckim F. Podziękowania dla @mbastakis.
- Wielowierszowe fragmenty rozwijają się poprawnie, gdy ⌘V służy do wklejania bez formatowania. Podziękowania dla @gmakstutis i @Xander-AJ.
- Historia schowka otwiera się nad pływającymi oknami. Podziękowania dla @mesqueeb za zgłoszenie i naprawienie tego błędu.
- Historia schowka, pasek poleceń i fragmenty tekstu ponownie sprawdzają aplikację docelową przed opóźnionym wklejeniem. Dwie pierwsze funkcje sprawdzają też układ klawiatury. Skopiowanie innej treści anuluje oczekujące wklejenie z paska poleceń.
- Polecenia ponownego uruchomienia i wyłączenia Maca na pasku poleceń respektują ustawienie macOS dotyczące otwierania okien po ponownym zalogowaniu. Podziękowania dla @pauloo27.
- Pasek poleceń znajduje teraz narzędzia systemowe, takie jak Dostęp do pęku kluczy. Podziękowania dla @iva-zhu i @khaled-0.
- Przy zamykaniu paska poleceń lub kończeniu pracy aplikacji przywracany jest układ klawiatury bez uruchamiania wyłączonych funkcji. Podziękowania dla @iva-zhu.
- Przytrzymanie Return nie zatwierdza już operacji na pasku poleceń. Aby potwierdzić, naciśnij Return ponownie lub kliknij.
- Półka sprawdza tożsamość pliku po przeniesieniu, ponownym uruchomieniu i otwarciu z menu. Jeśli plik mógł zostać zastąpiony, dwukrotne kliknięcie wymaga potwierdzenia.
- Obrazy przeciągane na Półkę z przeglądarek opartych na Chromium są przyjmowane bez oczekiwania na zawieszony transfer. Podziękowania dla @tenbux i @topluci.
- Narzędzie do czyszczenia pokazuje najpierw 100 największych plików w grupie, dzięki czemu duże grupy otwierają się płynnie. Kolejne pliki można wczytać na żądanie. Kreska oznacza częściowy wybór grupy. Podziękowania dla @SlimeNull.
- Po udanym czyszczeniu narzędzia do czyszczenia i odinstalowywania przy następnym otwarciu pokazują ekran początkowy. Podziękowania dla @7Eshaan i @sringesh.
- Zaplanowane skanowanie jest wznawiane po zamknięciu ostatniego okna podczas czyszczenia lub po wyłączeniu i ponownym włączeniu funkcji podczas skanowania.
- Panel aktualizacji rozpoznaje aktualizacje Homebrew, gdy w nazwie pliku aplikacji jest łącznik, a w katalogu spacja. Podziękowania dla @Valexander7 i @MrSergioRodrigo.
- Panel aktualizacji rozpoznaje zainstalowaną wersję także wtedy, gdy wydawca uwzględnia w niej numer kompilacji, który aplikacja podaje osobno. Podziękowania dla @priyanshuwalia i @U-EMP02.
- Panel aktualizacji pomija niejednoznaczne dopasowania pakietów. Wykluczenie aplikacji nie przypisuje już jej aktualizacji innej aplikacji o podobnej nazwie.
- Agenci AI znajdują konta Claude także w bezpośrednich podfolderach. Po przywróceniu dostępu do profilu limity, alerty i czas ostatniej aktualizacji odpowiadają wybranemu kontu. Podziękowania dla @signingoff-dubey.
