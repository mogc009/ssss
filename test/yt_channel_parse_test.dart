import 'package:flutter_test/flutter_test.dart';
import 'package:vidora/features/youtube/yt_channel_api.dart';

void main() {
  group('small helpers', () {
    test('ytText reads simpleText, content and runs', () {
      expect(ytText({'simpleText': 'a'}), 'a');
      expect(ytText({'content': 'b'}), 'b');
      expect(ytText({'runs': [{'text': 'x'}, {'text': 'y'}]}), 'xy');
      expect(ytText({'content': {'not': 'text'}}), '');
      expect(ytText(null), '');
    });

    test('ytSeconds', () {
      expect(ytSeconds('1:02:14'), 3734);
      expect(ytSeconds('٣:٢١'), 201);
      expect(ytSeconds('live'), 0);
      expect(ytSeconds(null), 0);
    });

    test('ytLastImage fixes protocol-relative urls', () {
      expect(ytLastImage({'thumbnails': [{'url': '//a/1'}, {'url': '//a/2'}]}), 'https://a/2');
      expect(ytLastImage(null), '');
    });

    test('redirect links are unwrapped and links are found without trailing punctuation', () {
      expect(ytUnwrapRedirect('https://www.youtube.com/redirect?event=x&q=https%3A%2F%2Fa.com%2Fb'), 'https://a.com/b');
      expect(ytUnwrapRedirect('https://example.com/x'), 'https://example.com/x');
      final l = ytLinksIn('زوروا https://example.com/a. وكمان (https://b.org/x) و https://example.com/a');
      expect(l.map((e) => e.url), ['https://example.com/a', 'https://b.org/x']);
      expect(l.first.title, 'example.com');
    });
  });

  group('ytCollect', () {
    test('reads videos, ignores sort-chip tokens and keeps the paging token', () {
      final root = {
        'contents': [
          {
            'richItemRenderer': {
              'content': {
                'videoRenderer': {
                  'videoId': 'a1',
                  'title': {'runs': [{'text': 'T'}]},
                  'lengthText': {'simpleText': '3:21'},
                  'shortViewCountText': {'simpleText': '1K'},
                  'publishedTimeText': {'simpleText': 'قبل يوم'},
                  'thumbnail': {'thumbnails': [{'url': '//i/x.jpg'}]},
                  'ownerText': {
                    'runs': [
                      {
                        'text': 'Ch',
                        'navigationEndpoint': {'browseEndpoint': {'browseId': 'UC1'}}
                      }
                    ]
                  },
                }
              }
            }
          },
          {
            'continuationItemRenderer': {
              'continuationEndpoint': {'continuationCommand': {'token': 'TOK'}}
            }
          },
        ],
        'chips': {
          'chipCloudChipRenderer': {
            'text': {'simpleText': 'الأحدث'},
            'isSelected': true,
            'navigationEndpoint': {'continuationCommand': {'token': 'CHIPTOK'}}
          }
        },
      };
      final p = ytCollect(root);
      expect(p.videos.length, 1);
      final v = p.videos.first;
      expect(v.id, 'a1');
      expect(v.title, 'T');
      expect(v.channel, 'Ch');
      expect(v.channelId, 'UC1');
      expect(v.duration, 201);
      expect(v.views, '1K');
      expect(v.thumbnail, 'https://i/x.jpg');
      expect(v.isShort, isFalse);
      expect(p.next, 'TOK');
    });

    test('reads short lockups, video lockups and playlist lockups', () {
      final root = [
        {
          'shortsLockupViewModel': {
            'onTap': {
              'innertubeCommand': {
                'reelWatchEndpoint': {'videoId': 's1'}
              }
            },
            'overlayMetadata': {
              'primaryText': {'content': 'عنوان'},
              'secondaryText': {'content': '29 ألف'}
            }
          }
        },
        {
          'lockupViewModel': {
            'contentType': 'LOCKUP_CONTENT_TYPE_VIDEO',
            'contentId': 'v9',
            'metadata': {
              'lockupMetadataViewModel': {
                'title': {'content': 'فيديو'},
                'metadata': {
                  'contentMetadataViewModel': {
                    'metadataRows': [
                      {
                        'metadataParts': [
                          {'text': {'content': 'Ch'}}
                        ]
                      },
                      {
                        'metadataParts': [
                          {'text': {'content': '2K'}},
                          {'text': {'content': 'قبل يوم'}}
                        ]
                      },
                    ]
                  }
                }
              }
            },
            'contentImage': {
              'thumbnailViewModel': {
                'image': {
                  'sources': [{'url': 'https://t/v.jpg'}]
                },
                'overlays': [
                  {
                    'thumbnailBottomOverlayViewModel': {
                      'badges': [
                        {
                          'thumbnailBadgeViewModel': {'text': '12:30'}
                        }
                      ]
                    }
                  }
                ]
              }
            }
          }
        },
        {
          'lockupViewModel': {
            'contentType': 'LOCKUP_CONTENT_TYPE_PLAYLIST',
            'contentId': 'PL1',
            'metadata': {
              'lockupMetadataViewModel': {
                'title': {'content': 'قائمة'}
              }
            },
            'contentImage': {
              'collectionThumbnailViewModel': {
                'primaryThumbnail': {
                  'thumbnailViewModel': {
                    'image': {
                      'sources': [{'url': 'https://t/p.jpg'}]
                    },
                    'overlays': [
                      {
                        'thumbnailOverlayBadgeViewModel': {
                          'thumbnailBadges': [
                            {
                              'thumbnailBadgeViewModel': {'text': '280 فيديو'}
                            }
                          ]
                        }
                      }
                    ]
                  }
                }
              }
            }
          }
        },
      ];
      final p = ytCollect(root);
      expect(p.videos.map((v) => v.id), ['s1', 'v9']);
      expect(p.videos[0].isShort, isTrue);
      expect(p.videos[0].thumbnail, 'https://i.ytimg.com/vi/s1/hqdefault.jpg');
      expect(p.videos[0].views, '29 ألف');
      expect(p.videos[1].duration, 750);
      expect(p.videos[1].channel, 'Ch');
      expect(p.videos[1].views, '2K');
      expect(p.videos[1].published, 'قبل يوم');
      expect(p.playlists.single.id, 'PL1');
      expect(p.playlists.single.count, '280 فيديو');
      expect(p.playlists.single.thumbnail, 'https://t/p.jpg');
      expect(p.shorts.length, 1);
    });

    test('duplicates are dropped', () {
      final r = {'videoId': 'd', 'title': {'simpleText': 't'}};
      final p = ytCollect([
        {'gridVideoRenderer': r},
        {'gridVideoRenderer': r}
      ]);
      expect(p.videos.length, 1);
    });
  });

  group('sections and sort chips', () {
    test('shelves become titled sections', () {
      final root = {
        'itemSectionRenderer': {
          'contents': [
            {
              'shelfRenderer': {
                'title': {'simpleText': 'أحدث'},
                'content': {
                  'horizontalListRenderer': {
                    'items': [
                      {'gridVideoRenderer': {'videoId': 'v1', 'title': {'simpleText': 't'}}}
                    ]
                  }
                }
              }
            },
            {
              'reelShelfRenderer': {
                'items': [
                  {'reelItemRenderer': {'videoId': 's1', 'headline': {'simpleText': 'h'}}}
                ]
              }
            },
          ]
        }
      };
      final s = ytSections(root);
      expect(s.length, 2);
      expect(s[0].title, 'أحدث');
      expect(s[0].videos.single.isShort, isFalse);
      expect(s[1].title, 'Shorts');
      expect(s[1].isShorts, isTrue);
    });

    test('a page without shelves becomes one untitled section', () {
      final s = ytSections({'a': {'videoRenderer': {'videoId': 'x', 'title': {'simpleText': 't'}}}});
      expect(s.length, 1);
      expect(s.single.title, '');
    });

    test('sort chips keep their reload tokens', () {
      final chips = ytSortChips({
        'x': [
          {
            'chipCloudChipRenderer': {
              'text': {'simpleText': 'الأحدث'},
              'isSelected': true,
              'navigationEndpoint': {'continuationCommand': {'token': 'A'}}
            }
          },
          {
            'chipCloudChipRenderer': {
              'text': {'simpleText': 'الأشهر'},
              'navigationEndpoint': {'continuationCommand': {'token': 'B'}}
            }
          },
        ]
      });
      expect(chips.map((c) => c.token), ['A', 'B']);
      expect(chips.first.selected, isTrue);
      expect(chips.last.title, 'الأشهر');
    });
  });

  group('channel header', () {
    final root = {
      'metadata': {
        'channelMetadataRenderer': {
          'title': 'هدوء',
          'description': 'وصف https://example.com/a.',
          'externalId': 'UC1',
          'avatar': {
            'thumbnails': [
              {'url': '//a/1'},
              {'url': '//a/2'}
            ]
          },
          'vanityChannelUrl': 'http://www.youtube.com/@hodoo',
        }
      },
      'header': {
        'c4TabbedHeaderRenderer': {
          'banner': {
            'thumbnails': [
              {'url': 'https://b/1'}
            ]
          },
          'subscriberCountText': {'simpleText': '450 ألف مشترك'},
          'videosCountText': {
            'runs': [
              {'text': '312'},
              {'text': ' فيديو'}
            ]
          },
          'subscribeButton': {
            'subscribeButtonRenderer': {'subscribed': true}
          },
        }
      },
      'contents': {
        'twoColumnBrowseResultsRenderer': {
          'tabs': [
            {
              'tabRenderer': {
                'title': 'الرئيسية',
                'selected': true,
                'endpoint': {'browseEndpoint': {'params': 'P0'}}
              }
            },
            {
              'tabRenderer': {
                'title': 'فيديوهات',
                'endpoint': {'browseEndpoint': {'params': 'PV'}}
              }
            },
            {
              'tabRenderer': {
                'title': 'Shorts',
                'endpoint': {'browseEndpoint': {'params': 'PS'}}
              }
            },
            {
              'expandableTabRenderer': {'title': 'x'}
            },
          ]
        }
      },
    };

    test('title, picture, counts, handle, subscription and tabs', () {
      final i = ytParseChannel(root, 'fallback');
      expect(i.id, 'UC1');
      expect(i.title, 'هدوء');
      expect(i.avatar, 'https://a/2');
      expect(i.banner, 'https://b/1');
      expect(i.subs, '450 ألف مشترك');
      expect(i.videoCount, '312 فيديو');
      expect(i.handle, '@hodoo');
      expect(i.subscribed, isTrue);
      expect(i.tabs.length, 3);
      expect(i.tabs.map((t) => t.kind), ['home', 'videos', 'shorts']);
      expect(i.paramsFor('videos'), 'PV');
      expect(i.paramsFor('playlists'), ytTabParams['playlists']);
      expect(i.links.single.url, 'https://example.com/a');
    });

    test('the new page-header layout is read too', () {
      final i = ytParseChannel({
        'header': {
          'pageHeaderRenderer': {
            'content': {
              'pageHeaderViewModel': {
                'title': {
                  'dynamicTextViewModel': {
                    'text': {'content': 'قناة'}
                  }
                },
                'image': {
                  'decoratedAvatarViewModel': {
                    'avatar': {
                      'avatarViewModel': {
                        'image': {
                          'sources': [
                            {'url': 'https://a/p'}
                          ]
                        }
                      }
                    }
                  }
                },
                'banner': {
                  'imageBannerViewModel': {
                    'image': {
                      'sources': [
                        {'url': 'https://b/p'}
                      ]
                    }
                  }
                },
                'metadata': {
                  'contentMetadataViewModel': {
                    'metadataRows': [
                      {
                        'metadataParts': [
                          {'text': {'content': '@qanat'}}
                        ]
                      },
                      {
                        'metadataParts': [
                          {'text': {'content': '1.2 مليون مشترك'}},
                          {'text': {'content': '88 فيديو'}}
                        ]
                      },
                    ]
                  }
                }
              }
            }
          }
        }
      }, 'UC9');
      expect(i.id, 'UC9');
      expect(i.title, 'قناة');
      expect(i.avatar, 'https://a/p');
      expect(i.banner, 'https://b/p');
      expect(i.handle, '@qanat');
      expect(i.subs, '1.2 مليون مشترك');
      expect(i.videoCount, '88 فيديو');
    });

    test('the About panel adds joined date, country, views and links', () {
      final base = ytParseChannel(root, 'x');
      final a = ytApplyAbout(base, {
        'aboutChannelViewModel': {
          'description': 'D',
          'joinedDateText': {'content': 'انضم في 1 يناير 2020'},
          'country': 'مصر',
          'viewCountText': '5 مليون مشاهدة',
          'links': [
            {
              'channelExternalLinkViewModel': {
                'title': {'content': 'موقعي'},
                'link': {'content': 'example.com/x'}
              }
            }
          ]
        }
      });
      expect(a.description, 'D');
      expect(a.joined, 'انضم في 1 يناير 2020');
      expect(a.country, 'مصر');
      expect(a.views, '5 مليون مشاهدة');
      expect(a.links.single.url, 'https://example.com/x');
      expect(a.links.single.title, 'موقعي');
      expect(a.title, base.title); // untouched
    });

    test('the About token is found inside the engagement panel command', () {
      expect(ytAboutToken({'a': {'showEngagementPanelEndpoint': {'x': {'continuationCommand': {'token': 'AB'}}}}}), 'AB');
      expect(ytAboutToken({'a': 1}), isNull);
    });
  });
}
