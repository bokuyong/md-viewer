# 표 렌더링 테스트

## GFM 기본 표 (정렬)

| 항목 | 왼쪽 | 가운데 | 오른쪽 |
|:---|:---|:---:|---:|
| 사과 | 빨강 | 100 | 1,200원 |
| **바나나** | `노랑` | 2,000 | 900원 |
| 포도 | ~~보라~~ | 30 | [링크](https://example.com) |

## 열 30개짜리 넓은 표 (가로 스크롤)

| 열1 | 열2 | 열3 | 열4 | 열5 | 열6 | 열7 | 열8 | 열9 | 열10 | 열11 | 열12 | 열13 | 열14 | 열15 | 열16 | 열17 | 열18 | 열19 | 열20 | 열21 | 열22 | 열23 | 열24 | 열25 | 열26 | 열27 | 열28 | 열29 | 열30 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 1-1 | 1-2 | 1-3 | 1-4 | 1-5 | 1-6 | 1-7 | 1-8 | 1-9 | 1-10 | 1-11 | 1-12 | 1-13 | 1-14 | 1-15 | 1-16 | 1-17 | 1-18 | 1-19 | 1-20 | 1-21 | 1-22 | 1-23 | 1-24 | 1-25 | 1-26 | 1-27 | 1-28 | 1-29 | 1-30 |
| 2-1 | 2-2 | 2-3 | 2-4 | 2-5 | 2-6 | 2-7 | 2-8 | 2-9 | 2-10 | 2-11 | 2-12 | 2-13 | 2-14 | 2-15 | 2-16 | 2-17 | 2-18 | 2-19 | 2-20 | 2-21 | 2-22 | 2-23 | 2-24 | 2-25 | 2-26 | 2-27 | 2-28 | 2-29 | 2-30 |
| 3-1 | 3-2 | 3-3 | 3-4 | 3-5 | 3-6 | 3-7 | 3-8 | 3-9 | 3-10 | 3-11 | 3-12 | 3-13 | 3-14 | 3-15 | 3-16 | 3-17 | 3-18 | 3-19 | 3-20 | 3-21 | 3-22 | 3-23 | 3-24 | 3-25 | 3-26 | 3-27 | 3-28 | 3-29 | 3-30 |
| 4-1 | 4-2 | 4-3 | 4-4 | 4-5 | 4-6 | 4-7 | 4-8 | 4-9 | 4-10 | 4-11 | 4-12 | 4-13 | 4-14 | 4-15 | 4-16 | 4-17 | 4-18 | 4-19 | 4-20 | 4-21 | 4-22 | 4-23 | 4-24 | 4-25 | 4-26 | 4-27 | 4-28 | 4-29 | 4-30 |
| 5-1 | 5-2 | 5-3 | 5-4 | 5-5 | 5-6 | 5-7 | 5-8 | 5-9 | 5-10 | 5-11 | 5-12 | 5-13 | 5-14 | 5-15 | 5-16 | 5-17 | 5-18 | 5-19 | 5-20 | 5-21 | 5-22 | 5-23 | 5-24 | 5-25 | 5-26 | 5-27 | 5-28 | 5-29 | 5-30 |
| 6-1 | 6-2 | 6-3 | 6-4 | 6-5 | 6-6 | 6-7 | 6-8 | 6-9 | 6-10 | 6-11 | 6-12 | 6-13 | 6-14 | 6-15 | 6-16 | 6-17 | 6-18 | 6-19 | 6-20 | 6-21 | 6-22 | 6-23 | 6-24 | 6-25 | 6-26 | 6-27 | 6-28 | 6-29 | 6-30 |
| 7-1 | 7-2 | 7-3 | 7-4 | 7-5 | 7-6 | 7-7 | 7-8 | 7-9 | 7-10 | 7-11 | 7-12 | 7-13 | 7-14 | 7-15 | 7-16 | 7-17 | 7-18 | 7-19 | 7-20 | 7-21 | 7-22 | 7-23 | 7-24 | 7-25 | 7-26 | 7-27 | 7-28 | 7-29 | 7-30 |

## 셀 안에 긴 한국어 문장

| 구분 | 설명 |
|---|---|
| 신청자격 | 공고일 기준 만 39세 이하이면서 창업 3년 이내인 기업의 대표자로서, 다른 정부 지원사업에 동시에 선정되지 않은 자 |
| 지원금액 | 최대 1억 원(평균 7천만 원) |

## raw HTML 표 (병합 셀)

<table>
<thead><tr><th rowspan="2">지역</th><th colspan="2">2025</th><th colspan="2">2026</th></tr>
<tr><th>상반기</th><th>하반기</th><th>상반기</th><th>하반기</th></tr></thead>
<tbody>
<tr><td>서울</td><td>120</td><td>135</td><td>150</td><td>160</td></tr>
<tr><td>부산</td><td colspan="2">80 (연간)</td><td>45</td><td>50</td></tr>
</tbody>
</table>

## 셀 안의 base64 이미지

| 아이콘 | 이름 |
|---|---|
| ![a](data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAABgAAAAYCAIAAABvFaqvAAAFEklEQVR4AR2TfZAXcwDGvyjclq5kVcKm+syc1TVdrCK1ZKi2u6G6HVFsxXjZOwxWLzS3lbdmextZUmgZUbfJVfboTdt0U2fPS6WtiJkVg5ZIYzMhLze/mc985nn+ef57xLmCgYJugnJBpUAV9BPUCmoE4wX1gjpBg2CpYIlgsyAUrBG8K2gVnBB8KfhHcFIgzpDoJDFEQpEYLDFUor/EWAlHYpzEdIk6ickST0vMk3heYpVEo8Q6iY8kPpM4LXFc4j8Jcb7MeTJCRpepkpFlrpS5XWaUzBMyj8vUytwr0yTzksxcmbdk1pW8U6ZF5rTMvzIn2hcuVlAVuivICp0UBihUKJgKtQo3KNyvcJ/CRIUmhQ0Kzyq8rrBdIVBoVUgV9it8rHBIQXRR6a6iqZSptOd+Kn1VJqlMV5mlYqvUq1gq81SaVbaprFZpKoVDKi0qf6u0qZxSEX00umpIGmUagzT6aega92vM0JipUaMxVWOaxjsaL2o8r/GGxjKNFRo7NfZpnNb4U+MPDdFBp1znAp2zdFSd/jqDdCbpjNeZqTNVZ5rOgzqLdVbqvKizpeRmnS90duvs1PlH52cdcanBeQYXGHQ2GGzQxwCDmw1uMrjd4AmDWoNHDd4xWGKw0mCVQbPB2wY7DA4aHDA4aZAaiN4mFSbtHmFytckwk0tNxppUmzxp0mDysMlsk+Umr5osNWk0WW2y1eRTk1aTT0y+M/nVRPS3uMjiEgvFosxiSKmOsnjEYqTFFIsJFpbFfIuFFi9YbLPYWOIXiz0Wf1l8b/GzhTjb5nybc2x0G83mKpsrbB60qbapsamzabB5zGalzXqbZTaxTZPNRpsvbD63abVps/nWRvR1kB2GOHR1GFgK1zqMdLAcTIfRDrMcHnIIHDY6xA5bHN50CB2+dtjv8KnDDw6fOwjF5UyXQS7XuQxwucxluMutLuNcRrnc7TLbxXZZ5PKeyxaXjS7rXV5x+cnlsMvfLsdcvncRPTx6elR5DPeo9KjwGOhR7XGbR42H7THBw/VY4rHY42WPNR6bPNZ7HPP4zOOAx68eRz2E5NPRR/Hp5VPlU+lzic9En+k+t/g4PlN8Zvk85zPH5zWftT6Rzzqf4z47fFp8fvP5xkf0CugS0C2gU0DngIqAoQF3BEwMmBkwOsAOeCBgRUAQ8GHA6hLvBewOaAk4HHAq4ETQftqQ8pCqECmkf0hlyICQ0SE3hNSGNISMC6kPeSZkbsjykPkhL4SsCDkesi9kb8iPISdDRHlE94huEV0iyiKqIoZFjI0wI2oiZkfURUyNeCpiaUQcsT1ifUQQsTMiizgY8U0J0T2mc4wWc03M0JjhMYNjboyZEXNnTEPMhJjJMc/FBDELYzbEvBTTHNMW81XMnphfYo7G7RdJuDyhY8LwhKsTeiT0TTASqkueknBPQrsXJCxO2JqwNuGDhMaEYwlfJ/yVcCThdILomtI7pXPKsJQrU0ak9Ey5JWVSyvUpdoqbclfKypQo5amUVSlbU9amHExpS9mX8nvKkRTRL6Myo0NGt4zLM6oylIw7M6wMN+O+EvUZyzM+yJif8XpGY6l+krE/48+MJGNvhuiZc0bOxTnlOVU5Q3N654zJMXJuzpmdU59j5czJeT/ntZwFORtymnL25OzKOZxzJGd/juhYcGHBRQXnFFQVDCjQCu4qGFNwW0FNQV3BowWLCpYUbC6YX/BuwaaCrwp2FewtOFFwqOB/fm5zdeEi6LsAAAAASUVORK5CYII=) | 빨강 |
| ![b](data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAABgAAAAYCAIAAABvFaqvAAAE50lEQVR4AR2Ta2zXdBSGf8rFrUMHSgETWMEAkgpOBwVUXNUY1GdmCqQgIJQYB6xOQ6DjZqQSlEvRIEvFKxRZYraSEIhFCE5LQKNlgBhq1AAWwxcrAyFUEMHL3yZPnrzny/vhnBzRTVAp6C0oEwwWDBdUC5oEzwiWCeYLJgmaBRsFbwoiweeCTYJWQSb4SnBK8KvgjEAMkqiSuFmiu0SFhC4xUOJhiRkSkyRekHAKr5T4UCKScCVaJXyJ3yRSiYMSlyS+lxD9ZaplusmUyYyV0WWGy0yTsWWelmmWaZCZIxPIhDLrZPbItBeck7kic0DmssxfMqKvglCoUbhFYYzCcIWRCpbCYoUVCihMUZih8JbCGoUWhd0KnkKbwnmFYwqHFDKFP0slPVXKVe5VGajygErvIj+pYqtMU3m5YKHKOpUNKptV2lVaVdpUDqicUPlZpUvlkororlGh0V+jSuNBjWEa4zQe0pitsULD0mjSmKGxVuMDjU0abRqhRrvGeY3jGkc0rmuc1RA36NyuU64zQaeXzjidap0pOgt1purYOssLtui06JT8qU5HEbp0jujs14l1TuuI8v/3QA+ohF5QDbXQCLPgWVgOi2EJvApb4D3YA/vAh044Ad/BH3ABRG+DSoN7DPoY3Gxwq8EIgxkG9QV1BrbBYoO1Bm8YvG6w1eATA9/gsMEJg58Mfjf4w0BUmHQ3uc3kVpO7TPqa3GEyzWSiySsmC02WFd5ossEkMtluUsrvmxwyOWryj8lhk3/N0tUs+lrcaFFlUWFRYzHAYpbFYxaPWyyzaLZosHjDoqXwxxa7LVotDlkctdhvkVtctRDDbEbZ9LFRbMbbjLEZYTPdZlJBs83Sgh02q2xW2+yx6bBptzlmc9zmW5vzNpdsRA+HUQ7CoafDnQ6jHWodXnSoc5jl0Oww16HR4R2HzQ5rHT5zCBy2OPzgcNRhv8M1h3OlhltchIvkcp/L/S79XIa6POWywOVll6YiNLqsdPnUZZPLzoJ9Lp0uJ12OuFx0+atUInv086jyqPUY71HjMdZjvke9x3QPx8PwWOAReLzm8bbHVo92j50exzwOeFzzOO2ReYiBPhU+o31u8hniM9JH8XnCp86n3meRz/M+DT6ezyqfDp/IZ1fBWZ9LPsd9Lvh0+QgRUBVQFlAbMK7wfQF1AU8GTA6oLzwvYE1AS+F1AXsDdgR0BVwMOB5wubAoC5FCakK6h4wJGRaihLwUMjvkkZB5IQtCGkPckPUhn4fsCNkYsjXkZEgccrRwFpZ+LaIyoiaiPGJIxMiI6ohHIqZGGBHNEU0Rz0W8G7E5wo/YG/FOxLaIOOJgxKmIzoiuCDE0pl/MgJheMVrMgzFDYubHTIyZGbM8Zk5MU4wfsyZmdcz6mF3F+GXMkZirMd/E/B0jBidUJvRMGJQwNGFEwsCERxPshPqExoRFCUsTWhJWFf4iYVvCZwknE+KEbxLOJJxNSldLGZBSltI/ZWzK+JS7U2anmCnTUxpSrJRFKZtT/JR1KdtSOlJ2pfyYciXl65QLKb+kiD4ZIzO0jPszaos8KmN+xsKMmRmvZMzLmJvhZfgZGzI6MtoyPso4nJFmdGZczLielZad0yunW46cMyHn3pyhOeQsyanLaciZnDMvpy1ndc7KnNaC7Tlf5XTm/JRzOudqzn/3m8Yna1SPOQAAAABJRU5ErkJggg==) | 파랑 |
